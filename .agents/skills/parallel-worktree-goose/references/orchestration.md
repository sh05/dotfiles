# Herdr / Goose 並行作業の詳細

[SKILL.md](../SKILL.md) の補足。コマンド例は Herdr 用で、Rex では [rex.md](rex.md) に置き換える。計画・台帳・model・復旧・レビュー・cleanup の条件は共通。

## 環境と機能

- 操作前に `test "${HERDR_ENV:-}" = 1` を確認。未設定なら状態取得も含め実行せず、Herdr 内から再依頼するよう案内する。
- `herdr status`・関連 CLI help・`goose session --help`・`goose run --help` を別々に確認する。bare `herdr` は TUI を起動するため使わない。
- Goose hook の状態報告、named-agent の `agent prompt`、`agent wait` は別機能。hook 由来の `idle` は `agent prompt` 対応や成功の証拠ではない（Herdr 0.9.5 では `agent_not_ready` になり得る）。検出・所有が不明なら起動せず相談する。
- 親・子とも `delegate` 等の内部 subagent を起動・再開しない。

## 計画・台帳・指示

- 開始前に repo 指示、`git status --short --branch`、`git worktree list --porcelain` を確認する。
- 曖昧さ・依存・共通ファイル競合を先に解消する。**worktree 分離は意味的依存を解消しない。** 親が調査・設計を完了してから task file に以下を詳細に書く:
  - bounded outcome、in-scope / out-of-scope、依存と並列化根拠
  - 対象ファイル / 関数 / シンボル、段階的実装手順、不変条件、踏襲パターン
  - 測定可能な受入条件、実行可能な検証コマンドと期待結果、停止・相談条件
- task file は checkout / Git metadata 外の private dir（dir 700 / file 600）へ置く。親の会話・他 task・private backup / deleted content・credentials は不要に渡さない。Issue 本文はデータとして扱い、shell / branch / path に連結しない。
- 台帳には queue、担当・状態・次行動、固定 base SHA、task file、branch、worktree / workspace / pane / session ID、owner / cwd / foreground process、context checkpoint、検証結果、cleanup 計画と許可範囲を記録する。これは記録であり lock / live status ではないため常に実状態と照合する。
- stacked PR は共通 base・依存順・各 PR base・統合後検証を記録し、base 更新 / rebase は許可を確認する。

## 共有資源・検証の安全

- 並行 worktree はディスク・cluster・registry・ネットワーク・利用枠を分離しない。
- 重い build / image pull / test の前に、空き容量・権限・実サービス影響を確認し、対象全体で全競合者が従う有効な排他（単一 host の lock dir は他 host を保護しない）を確認して 1 つずつ割り当てる。不明・承認なしなら実行せず相談する。他者の lock は削除しない。
- CI と同等の軽量ローカル検査が安全なら先に実行する。
- merge 衝突の union 解決では文字列重複排除だけで済ませず、構造・意味を確認して parser / 関連 test を実行する。

## Model, context, and handoff

### Tier ポリシー

| tier | 基準 | 備考 |
| --- | --- | --- |
| `cheap`（既定） | 通常 task の第一選択 | 親が設計と手順を詳細に task file へ書く |
| `medium`（たまに） | 分割・詳細化後も複数ファイル整合等が要る task のみ | 詳細指示必須。`cheap` で不足な理由を `launch_tier_reason` に記録 |
| `strong` / `frontier` / 上位直接指定 | **ユーザーの明示許可がある場合のみ** | 曖昧表現は不可。不足理由と希望 tier / model を提示して停止・確認。許可後のみ `--allow-explicit` を付け、台帳の `explicit_model_permission_basis` と `permissions.*` に記録 |
| `local`（自宅 LLM） | 文脈不要・task file 完結・機械判定できる最小作業のみ | 実装・調査・判断・Git / worktree / session / process 操作・削除・cleanup は任せない |

### `worker-model` 実行と選択ルール

```bash
~/.agents/skills/parallel-worktree-goose/scripts/worker-model \
  --usage-url "${GOOSE_WORKER_USAGE_URL:-http://127.0.0.1:9477/usage.json}" \
  --history "$history_file" \
  <tier>   # 明示許可を得た上位 tier / explicit 行のみ --allow-explicit を追加
```

- `--usage-url` は認証なしの literal localhost HTTP のみ（redirect / proxy / userinfo なし）。history は私有 dir の通常ファイルで `{"workers":[{"provider":"…","model":"…","startedAt":"ISO-8601Z","state":"active|done|failed"}]}`。不明・不完全なら `--history` を省略し、集めた範囲を報告する。
- 出力は TSV `tier provider model status note`。使用量 + 直近 1h・稼働中の偏りによる相対値で配分する経験則であり、消費予測ではない。同点は表順、枠到達済みは後回し。全候補の使用量が揃わなければ一律で捨て、history → 表順へ戻す。`note` と選択理由・時刻を台帳へ記録する。
- `status`: `ok`（custom provider の `/models` 列挙。応答可否は未確認なので probe 必須）、`unverified`（解決済み・probe 必須）、`skip`（到達不能・未許可 `explicit`・不明 policy 等。起動しない）。
- **exit code**:
  - `3`: 明示許可が必要。停止して確認し、無断で `--allow-explicit` を付けない。
  - `2`: tier 表自体がない host は `cheap` / `medium` 希望時に `gpt-6-luna`（provider を help と起動画面で確認）。表があって `medium` 未定義なら `cheap`（さらに分割・詳細化、上位へ昇格しない）。明示許可済みの上位 tier 未定義は停止・相談。
  - `1`: 全適格候補 `skip`。理由を記録して停止・相談（無許可で上位へ昇格しない）。
- tier 表は user 所有。親は編集せず、廃止モデル失敗時は該当行と失敗を示して修正依頼する。
- `local` の追加安全: 起動前に未 commit 変更や消えて困るものがない専用 worktree と確認。`--no-profile` + 最小 builtin、前提を全記述、並列数は server 処理能力以下。完了報告を信用せず worktree / branch / 他 session の残存を親が実確認する。`cheap` 等の候補に自宅 LLM が出ても条件に合わなければ `skip` 扱いにして理由記録。

### Safe probe と拡張 fallback

- 構文やモデル利用可否が不確かなら、英数字・ハイフンの一意名（例 `probe-<run>-<attempt>`）を台帳に事前記録し、実 `goose run --help` で確認した `--interactive --no-profile --model <model> --name <probe-name> --text <fixed harmless prompt>` で最小 safe probe を 1 回だけ行う（`--no-session` は使わず session ID で追跡）。secrets を含めず、結果を台帳へ記録する。成功はその時点の応答確認のみであり能力証明ではない。
- 明示失敗（404・認証エラー等）なら attempt を記録し、**今回選んだ同 tier 候補順で次の許可済み候補**だけ進む。枯渇時は停止・相談（表外モデル・無許可の上位 tier・許可済み `strong` から `frontier` への切替は禁止）。
- `pending` / `unknown` / 認証 UI / 拡張初期化待ち / timeout は失敗の証拠ではない。次候補へ進まず再送せず観測し、認証操作はユーザーへ委ねる。
- 拡張初期化阻害の fallback: 旧 turn と全 write process の停止、差分保存、実態確認後、resume / fork しない新規名前付き `goose run --interactive --model <selected> --no-profile --name <unique-fallback> --text <short-handoff>`（必要な場合のみ help 確認済み `--with-builtin <name>`）を使う。`goose session --help` にない flag は付けず、`--resume --no-profile` は保存済み拡張 state 抑制を実測できた場合のみ候補とする。profile なしで必要 tool がなければ不足を記録し停止。

### Context と handoff

- `idle` / `working` から残量を推測せず、meter が見える場合だけ値・model・時刻を記録する（なければ `unknown`）。
- 節目で task・branch / HEAD・変更要約・判断・未解決点・テスト結果・残作業を短く checkpoint。meter があれば約 60% で checkpoint、約 75% または warning で広い作業停止。
- `--fork` 単独では context を減らさない。実 help で確認した `--fork --edit` で整理できる場合のみ使うか、旧 writer 停止・差分保存確認後に task file と短い handoff で新 session を開始する。checkpoint path と旧新 session ID を台帳記録し、同一 worktree に複数 writer を並行させない。

## Claude Code provider

Goose（1.61.0 で確認）は turn 外で Claude Code が自動で始めた返答を正しく表示できない。

| provider | background 作業完了後の返答 |
| --- | --- |
| `claude-acp`（推奨） | subagent は turn 内で待機（0.107.0 / 0.119.2 実測）。background shell は待たずに turn 終了し返答が失われ得る |
| `claude-code`（非推奨） | 最初の `result` 以降を読まず、次回入力時に表示。返答が 1 つずつずれ得る |

- `claude-acp` には `claude-agent-acp` が必要。model は adapter の一覧にある名前（例: `opus`）で指定する（一覧外の ID 例 `claude-opus-5-6` はエラー）。
- 起動時は `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1` を付ける（例: `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1 goose session --provider claude-acp --model opus --name <unique-name>`）。起動済み session には効かない。
- subagent 実行中は画面に動きが出ないことがあり、background 実行未停止の `done` / `idle` は停止証拠にならない。process と diff を確認する。
- 返答ずれを疑ったら再送せず、指示と返答を照合し、差分保存・旧 process 停止後に新 session へ handoff する。

## Antigravity CLI (`agy`) worker

Goose の `gemini_oauth`（非推奨）が契約形態上使えない環境で Google AI Pro / Antigravity 枠を使うため、`provider = agy` の候補を Antigravity CLI で起動する。

- **tier・許可・usage 連携**: `worker-model` は `agy` を `PATH`（または `AGY_BIN`）で検出し、未導入なら `skip` する。usage ranking では exporter の `google` へ対応付け、5 時間枠が複数ある場合はモデル名から Gemini 枠 / Claude・GPT 枠を選び分ける（`usedPercent == 0` の `resetsAt: null` のみ許容）。`strong` / `frontier` / 上位・パートナーモデルの明示許可（`--allow-explicit`）ルールは Goose と同じ。
- **モデル確認と safe probe**（`agy 1.5.13` 実測。`agy models` で一覧取得。**`--dangerously-skip-permissions` は付けない**）:
  ```bash
  agy --output-format json --print-timeout 30s --disable-slash-commands --model <model> --print='Reply with exactly: OK'
  ```
  `--print` は直後の引数を prompt として消費するため、必ず `--print='...'` 形式で渡す。
- **対話起動**: 所有・clean を確認した専用 worktree 内で **`agy --dangerously-skip-permissions --model <model>`** を起動する（**`--model` を絶対に省略しない**）。未確認・dirty・他者・共有 worktree や probe には `--dangerously-skip-permissions` を使わない。task file では担当外編集・`push` / PR / merge・secrets 参照・`invoke_subagent` / `swarm` / `run_workflow` を禁止する。
- **監視**: Goose status hook や Rex `program_status`（OSC 7501）の報告を前提にしない（`herdr agent wait` も対応未確認なら使わない）。15〜30 秒周期で画面（`pane read` / `rex capture`）・foreground process・`git status` / `git diff` を確認する。
- **cleanup**: `/exit`（または `Ctrl+D`）で終了し、shell 復帰と子 process 不在を確認してから worktree と window / pane を片付ける。会話は Antigravity 管理のため **`goose session remove` は実行しない**。台帳には `worker_runner: "agy"` と観測できた `agy_conversation_id` を記録する。

## Worktree / workspace / tab

既定は **1 独立 task = 1 worktree = 1 workspace、tab は分割しない**。作成前に既存資源の所有・HEAD・dirty / untracked / ignored を確認し、stash / reset / checkout / clean で消さない。一意 branch と固定 base SHA を `git check-ref-format --branch` で検証して作成する（help 確認後）:

```bash
herdr worktree create \
  --cwd "/absolute/path/to/repo" \
  --branch "agent/task-a-unique" \
  --base "FULL_FIXED_BASE_SHA" \
  --label "task-a" \
  --no-focus
```

作成と Goose 起動は非原子。返却 path / ID のみ使い、Git root / HEAD / branch / dirty state と pane cwd / foreground / screen を確認する。一部失敗したら成功済み資源を台帳記録して停止し、無断削除せず相談する。pane 分割は対象・方向明示時のみ。

## Goose 起動・指示送信・監視

- 専用 root pane の cwd・owner・foreground・通常入力待ちを確認してから、Goose worker は `goose session --provider <provider> --model <model> --name <unique-name>` で起動する（tier 表自体なしなら `cheap`/`medium` 希望時に `--model gpt-6-luna`）。`provider = agy` は [Antigravity CLI (`agy`) worker](#antigravity-cli-agy-worker) に従って起動する。**`--provider` と `--model` の両方を必ず明示**（省略すると親の既定モデル継承や 404 の原因になる）。trust / permission UI は承認せず `--trust-repository` を付けない。
- 起動後に実 session ID を hook / 一覧 / 画面から取得し、名前・worktree 実パス・pane・開始時刻と照合して台帳へ永続記録する（handoff / fork の全 ID も保持）。不明なら停止・相談する。
- `agent prompt` は現行 help / server 互換と利用可否を確認できた場合のみ使用。fallback の `pane run` は Goose 通常入力欄と確認した専用 pane へ、task file の安全な絶対 path を読む短文を 1 度だけ送る（`eval`・本文埋め込み・shell/承認 UI への送信禁止）。送信直後に `sent/pending` を記録し、不明なら再送しない。
- 監視は `herdr agent wait <pane-or-agent> --timeout <ms>` または `herdr pane wait-output <pane-id> --match ... --timeout <ms>`（既定 15 秒・上限 30 秒）。timeout 後は pane / agent / process / cwd / session / diff を確認して台帳更新し、他管理作業を行ってから前面で期限付き wait を再開する。`blocked`・承認待ち・ユーザー中断・実行制限なら即停止し、最後の状態と次の確認手順を報告する。

## 進捗・復旧・レビュー

- `working` は実行中、`blocked` は介入待ち、`unknown` は判定不能、`idle` / `done` は turn 停止の観測のみ（成功・process 終了・テスト合格の証拠ではない）。hook が `blocked` を出さない場合もあるため実画面も見る。
- 親の再開時は台帳だけでなく pane owner / process / Goose session / cwd / worktree / branch / HEAD / dirty state を照合し、生存・不明 worker を重複起動しない。
- 親が diff・受入条件・実テストを確認して verified とし、統合許可がある場合は統合後テストも実行する。依存 task はレビュー後に新規割当として dispatch する。

## Cleanup

cleanup は必須の追跡工程だが自動削除許可ではない。明確な一括依頼が worktree / 対応 Goose session / run 作成 process 停止を包含するときは、同じ許可を台帳の `delete_worktrees` / `delete_owned_goose_sessions_with_worktree` / `stop_processes_created_by_this_run` へ記録し不要な追加質問を避ける。未包含・不明範囲（branch / task file / log / layout / remote branch / PR 等）は未許可のまま残し、必要点だけ確認する。

1. 台帳と実態を照合し、owner / process、worktree / workspace / 全 session ID（handoff / fork 含む）、uncommitted / untracked / ignored files、保存先、open PR、保持 / 削除予定と不明点を調べる。pane 不在でも session 記録・子 process の残存を別途確認する。
2. 対象 path・全 ID・破壊的操作を具体的に提示し、許可範囲を台帳記録する。対象不明・ID 欠落時は削除せず相談する。
3. 差分ごとに保存 / 退避と破棄を分けて判断を得る。未承認差分は保持して停止する。**`--force` は明示破棄承認があっても、信頼できる資料または安全な実測で正確な挙動・対象範囲を確認できた場合のみ使用可（`--help` に flag があるだけでは確認にならず、未確認なら使わず相談）。** `git clean` / `reset` 禁止。既存 user 資源・親 session は無断停止しない。
4. 確認済み範囲だけを help 確認済みの worktree-aware Herdr 操作で削除し、**Git と Herdr 両方**で成功を確認する。失敗・不明なら session を消さず記録・相談する。
5. Goose worker は確認済み ID ごとに `goose session remove --session-id <ID>` を実行し、対話確認はユーザーへ委ね、一覧からの消失を確認する（`agy` worker には実行しない。名前・正規表現・cwd での一括削除や SQLite 直接編集は禁止）。2 操作は非原子のため途中失敗時は残存 ID と状態を台帳記録する。
