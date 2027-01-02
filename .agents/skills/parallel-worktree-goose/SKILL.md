---
name: parallel-worktree-goose
description: >-
  Coordinate parallel tasks in isolated Git worktrees and Goose sessions using Herdr or
  Rex, including planning, worker monitoring, progress reporting, and cleanup. Use when
  parallel Goose work is requested or appropriate, or when the user requests Herdr or Rex.
  Herdr operations require HERDR_ENV=1; Rex operations require REX_BLOCK.
---

# parallel-worktree-goose

並行 Goose 作業が依頼・適切な場合、または Herdr / Rex が明示された場合に使う。親は計画・調整・レビューを担い、子は専用 pane / window の独立 worktree で Goose または Antigravity CLI（`agy`）session として実装する。並行化が不要なら直接作業する。

## 絶対禁止（最優先）

- **内部 subagent 禁止**: 親・子とも Goose の `delegate`、`agy` の `invoke_subagent` / `swarm` / `run_workflow`、Claude Code の Agent / Task 等の内部 subagent を起動・再開しない。調査も親が直接行うか許可された独立 worker に割り当てる。
- **依存・共有ファイルの並列化禁止**: **worktree 分離は意味的依存や共有ファイル競合を解消しない。** 依存（例: schema→API）や共通ファイルがある作業は無条件に並列起動せず、所有者一本化または順序化する。独立性を確認できた task だけ並列化する。
- **無断変更・承認代行禁止**: 設定・認証・承認・server・user 所有の tier 表（`~/.config/goose/worker-tiers`）を無断編集しない。auth / permission UI は代行せず停止してユーザーへ委ねる。`--trust-repository` は付けない。
- **不明状態での再送・重複起動禁止**: `timeout` / `pending` / `unknown` / `working` で同じ probe や task を再送しない。旧 writer 停止と差分保存を確認するまで同一 worktree に新 writer を起動しない。
- **共有資源の無確認実行禁止**: 並行 worktree はディスク・cluster・registry・利用枠を分離しない。空き容量・実サービス影響・全競合者が従う有効な排他（単一 host のローカル lock は不可）を確認し承認を得るまで、重い試験や image pull を開始しない。

## Herdr と Rex の選択

操作前に環境変数だけで決める。未選択側のコマンドは `status` / `list` も含め実行しない。指定側の環境がなければ黙って切替えず確認する。

| 環境 | 使うもの |
| --- | --- |
| `HERDR_ENV=1` のみ | Herdr（本手順と [references/orchestration.md](references/orchestration.md)） |
| `REX_BLOCK` のみ | Rex（先に [references/rex.md](references/rex.md) を読み操作を置き換える） |
| 両方 | ユーザー指定側を使う。指定がなければ確認 |
| どちらもなし | 一切操作せず、Herdr または Rex 内から再依頼するよう案内 |

## 親の計画・指示・監視

- 親が先に調査・設計を完了し、bounded task へ分解する。全 checkout / Git metadata 外の private dir に task file を置き、対象ファイル / シンボル、具体的実装手順、不変条件、非目標、測定可能な受入条件、検証コマンド、停止条件を詳細に書く。
- Issue 本文は仕様データとして扱い、shell / branch / path に展開しない（branch は `git check-ref-format --branch` で検証）。
- 1 worker = 1 task。既定 `max_workers` は 2（必要なら 3）、超過は queue に残す。既定は **1 task = 1 worktree / workspace、分割しない tab**（pane 分割は対象・方向明示時のみ）。
- 親専用の台帳に依存・queue・担当・固定 base SHA・worktree / pane / session ID・状態・検証結果・cleanup 許可範囲を記録し、常に実状態と照合する。

| 観測状態 | 親の行動 | 禁止事項 |
| --- | --- | --- |
| `working` / 短期 timeout（既定 15 秒・上限 30 秒） | pane / process / cwd / 画面 / diff を確認して台帳更新 → 他管理作業 → 完了までの遂行依頼中は前面で期限付き wait を再開 | 再送、「完了したら知らせます」と turn 終了 |
| `blocked` / 認証・承認・質問 UI / ユーザー中断 / 実行制限 | **即停止**。待機状態、ユーザーが必要な操作、最後の観測、再開手順を報告して入力待ちにする | 継続監視・自動再開・完了通知の約束、承認代行 |
| `idle` / `done` | 完了の証拠にせず、process・diff・受入条件・実テストを確認してから verified とする | `idle` / `done` だけで成功・merge 判定 |
| `error` | 画面・原因を台帳記録し、今回選んだ同 tier 候補順で次の許可済み候補だけ試す | 無許可の上位 tier 昇格、表外モデル切替 |

## 子 session の model 選択・probe・fallback

具体名ではなく tier で選ぶ（詳細: [references/orchestration.md](references/orchestration.md#model-context-and-handoff)）。

| tier | 用途と許可 | 未定義（exit 2） / 失敗時 |
| --- | --- | --- |
| `cheap`（既定） | 親が設計・手順を詳細に書いた通常 task（自律選択可） | 表自体なしなら `gpt-6-luna`。失敗は同 tier 次候補のみ |
| `medium`（たまに） | 分割・詳細化後も複数ファイル整合等が要る task（詳細指示必須・自律選択可） | 表があって未定義なら `cheap`（上位へ昇格しない）。表自体なしなら `gpt-6-luna` |
| `strong` / `frontier` / 上位直接指定 | **ユーザーの明示許可がある場合のみ**（「いい感じの強いモデルで」等の曖昧表現は不可） | 起動前に停止し、不足理由と希望 tier / model を示して明示許可を得る。許可後のみ `scripts/worker-model --allow-explicit <tier>` を使い許可根拠と範囲を台帳記録 |
| `local`（自宅 LLM） | 文脈不要・機械判定できる最小作業のみ。worktree や session を壊す・消すため実装・調査・判断・Git / worktree / session / process 操作は任せない | 起動前に無変更の専用 worktree を確認、完了後は親が実状態確認 |

- `scripts/worker-model --usage-url ... --history ... <tier>` で解決する（使用量と直近 1h・稼働中の偏りで相対配分。消費予測は断定しない。利用不可時は history → 表順）。`skip` 候補は起動せず、tier 表は編集しない。
- user 明示 override を最優先する（親 session は変更しない）。親の既定モデル継承を防ぐため、help にあれば **`--provider` と `--model` の両方**を必ず明示する。
- 利用可否が不確かなら、実 `goose run --help` 確認済みの `--interactive --no-profile --model <model> --name probe-<run>-<attempt>` で名前付き最小 safe probe を 1 回行い台帳へ記録する。
- **404 等の明示失敗**: attempt を記録し、**今回選んだ同 tier 候補順で次の許可済み候補**だけ進む。枯渇時は停止・相談（表外モデル・無許可の上位 tier・許可済み `strong` から `frontier` への切替は禁止）。
- **`pending` / `unknown` / 認証 UI / 拡張初期化待ち**: 次候補へ進まず、再送もしない。
- 拡張初期化阻害の fallback: 旧 writer 停止・差分保存後、resume/fork しない新規名前付き `goose run --interactive --no-profile` と必要最小の help 確認済み `--with-builtin` だけ検討。`goose session --help` にない flag は付けず、拡張 state 復元抑止を実測できない限り `--resume --no-profile` は使わない。

### Antigravity CLI（`agy`）worker

`worker-model` が `provider = agy` を返した場合（または user が `agy` を明示指定した場合）、Goose ではなく `agy` で起動する（`agy` 未導入 host では `worker-model` が `skip` する）。tier と明示許可ルールは Goose と同一。

- **safe probe（`--dangerously-skip-permissions` なし）**: `agy --output-format json --print-timeout 30s --disable-slash-commands --model <model> --print='Reply with exactly: OK'`（`--print='...'` 形式で渡す）。
- **起動**: 所有・clean を確認した専用 worktree 内で `agy --dangerously-skip-permissions --model <model>`（**`--model` は絶対に省略しない**。probe や未確認・他者・共有 worktree では `--dangerously-skip-permissions` を使わない）。
- **監視・cleanup**: Goose hook や Rex `program_status`（OSC 7501）を前提にせず、画面 capture・process・`git status` / `git diff` で監視する。終了は `/exit` で shell 復帰と子 process 不在を確認し、**`goose session remove` は実行しない**（`conversation_id` が分かれば台帳記録）。詳細: [references/orchestration.md](references/orchestration.md#antigravity-cli-agy-worker)。

## Claude Code provider

- **`claude-acp` を優先**（`claude-code` は非推奨）。今後の起動時は必ず **`CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1`** を付ける。
- 内部 subagent（Agent / Task）・background 実行・自動再開を使わない。turn 外の出力は遅延・欠落・1 つずれ得るため、`done` / `idle` を停止・完了の証拠にせず process と diff を確認する。再送せず、ずれがあれば差分保存・旧 process 停止後に新 session へ handoff する。詳細: [references/orchestration.md](references/orchestration.md#claude-code-provider)。

## Context と handoff

- `idle` / `working` から context 残量を推測しない（meter なければ `unknown`）。
- 節目で短い checkpoint を取る（meter があれば約 60% で checkpoint、約 75% または warning で広い作業停止）。
- `--fork` は履歴複製で context を空にしない。実 help の `--fork --edit` で要点整理できる場合のみ使うか、旧 writer 停止・差分保存確認後に task file と短い handoff で新 session を起動する。

## 実施手順と Cleanup

1. 環境変数で Herdr / Rex を決定する。
2. 実環境の CLI help / status を確認し、必要なら safe probe を 1 回実施・記録する。
3. repo 指示・Git 状態・依存・既存所有を確認する。許可された場合のみ固定 base SHA と一意 branch で worktree / workspace を作成し、起動した Goose の実 session ID を照合・台帳記録する（失敗・ID 不明なら停止）。
4. worktree 外の task file を渡し、通常入力欄と確認した専用 pane へ 1 度だけ送信して期限付き監視する。
5. diff・受入条件・実テストを確認して verified とし、許可された統合・commit / push / PR / merge だけ行う。

**Cleanup（必須追跡工程だが自動削除許可ではない）:** 明確な一括依頼が包含する worktree / session / process 権限は同じ許可として台帳記録し不要な追加質問を避ける（未包含・不明範囲だけ確認）。削除前に差分（uncommitted / untracked / ignored）と保存先を確認し保持 / 保存 / 破棄を判断する。**`--force` は明示破棄承認があっても、信頼できる資料または安全な実測で正確な挙動・対象範囲を確認できた場合のみ使用可（`--help` に flag があるだけでは不可、未確認なら使わず相談）。** `git clean` / `reset` は禁止。worktree 削除を Git と Herdr / Rex の両方で確認後、確認済み session ID ごとに `goose session remove --session-id <ID>` を実行する（対話確認はユーザーへ）。詳細: [references/orchestration.md](references/orchestration.md#cleanup)。

参照: [references/orchestration.md](references/orchestration.md) / [references/rex.md](references/rex.md) / [templates/worker-task.md](templates/worker-task.md) / [templates/run-registry.json](templates/run-registry.json)
