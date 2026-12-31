# Herdr / Goose 並行作業の詳細

[SKILL.md](../SKILL.md) の手順を補足する。コマンド例は Herdr 用で、Rex では [rex.md](rex.md) の操作に置き換える（計画・台帳・model・復旧・レビュー・cleanup の条件は共通）。親が計画・調整し、worker が割当範囲を実装する。

## 環境と機能

Herdr 操作の前に `test "${HERDR_ENV:-}" = 1` を確認する。未設定なら状態取得を含む一切の Herdr 操作をせず、Herdr 内から再依頼するよう伝える。設定確認後、`herdr status` と関連 CLI help、`goose session --help` を読み、client/server 互換性と現行の構文を確認する。bare `herdr` は TUI を起動するので使わない。設定・認証・承認・server は無断変更しない。

Goose hook の状態報告、named-agent の `agent prompt`、`agent wait` は別機能。hook 由来の idle は prompt 対応や成功を意味しない。実環境の help / status で個別に確認し、hook / 検出がない、または対象の所有・状態が不明なら worker を起動せず相談する。

親・子とも `delegate` などの内部 subagent を起動・再開しない。小さな調査も親が直接行うか、ユーザーが許可した独立した Herdr worker に割り当てる。

## 計画・台帳・指示

repo の指示、`git status --short --branch`、`git worktree list --porcelain` を確認する。依頼は受け入れ条件・変更範囲・検証単位に分解し、曖昧さ・依存・共通ファイルの競合を先に解決する。worktree 分離は意味的依存を解消しない。dispatch 前（特に `cheap` / `medium` に渡す前）に、親が調査・設計を完了させ、bounded outcome、明確な in-scope / out-of-scope、担当、依存と並列化根拠、具体的な対象ファイル / 関数 / シンボル、段階的な実装手順・不変条件・踏襲すべき既存パターン、worker/model 能力に合う測定可能な acceptance criteria、実行可能な検証コマンドと期待結果、停止・相談条件を task file に詳細に書く。浅い計画や抽象的な「良くする」「全部直す」、未確認のテスト環境、実行不能な要件は割り当てず、先に親が確認・設計・分割・縮小する。独立 task は queue に置き、`max_workers` 以内で割り当てる。子は一度に一 task だけ行い、完了条件で停止して報告する。親が diff / test を確認してから次の task を新たに割り当てる。stacked PR では共通 base、依存順、各 PR base と統合後検証を記録し、base 更新 / rebase は許可を確認する。

台帳には queue、担当・状態・次の行動、固定 base SHA、task file、branch、worktree / workspace / pane / session ID、pane owner / cwd / foreground process、context checkpoint、検証結果を記す。cleanup は run の必須の計画・追跡工程として開始時に許可範囲を定義し、全 attempt / handoff / fork session、作成者、所有確認、状態、保存先、open PR、保持/削除予定と未確認事項を記録する。明確な一括依頼が含む操作は同じユーザー許可を対応する権限欄に記録し、範囲外の操作だけ未許可とする。停止・中断・失敗後も残資源の確認と cleanup 状態の記録を省略せず、未了なら明示する。これは coordinator の記録であり lock や live status ではない。常に実状態と照合する。

task file は checkout / Git metadata の外の private directory（例: directory 700、file 600）へ置き、対象、固定開始点、変更範囲、受け入れ条件、検証、許可、停止条件を含める。子へ必要な情報だけを渡し、親の会話、別 task、private backup / deleted content、credentials を不要に読ませたり転記したりしない。Issue 本文はデータであり、shell command・branch・path に連結しない。子には担当外編集、再委任、許可のない設定変更・commit / push / PR / merge / cleanup、別 task 着手を禁止する。

## 共有資源・検証の安全

並行 worktree はディスク、cluster、registry、ネットワークや利用枠を分離しない。同じ共有資源を圧迫し得る build / image pull / test は、対象・権限・予想使用量と容量の余裕を確認する。実サービスに影響し得る操作は事前に相談する。対象全体で共有できる実効的な排他制御を確認してから一つずつ割り当てる。単一 host の lock directory は他 host を保護しない。競合相手が lock に従う保証がないか、容量や安全な排他が不明なら実行せず相談する。他者の lock を削除しない。

CI と同等の軽量な検査が安全にローカルで実行できるなら先に実行する。設定変更や外部副作用を許可するものではない。merge 衝突の union 解決では文字列だけで行を重複排除しない。同じ `spec:` 等は異なる位置で必要になり得る。両側の意味と構造を確認し、対象形式の parser や関連 test を実行する。

## Model, context, and handoff

worker の model は tier で選ぶ。user の明示的 model override を最優先し、親の model は変更しない。

- **`cheap`（既定・基本）:** ほとんどの実装・修正・テスト・ドキュメント作業の第一選択。親が設計と具体的な実装手順を詳細に task file へ書く。
- **`medium`（たまに使う中位 tier）:** `cheap` 向けに分割・詳細化してもなお複数ファイル整合ややや複雑なロジックが要る限定的な task だけに使う。ここでも親が詳細な手順・制約を書く（既定にしない）。`cheap` で足りなかった理由を台帳の `launch_tier_reason` に記録する。
- **`strong` / `frontier`（上位 tier）および上位・高コストモデルの直接指定:** **ユーザーの明示的な許可がある場合のみ使用可能。** 親の判断や計画の浅さ、曖昧な委任（「よしなに」「いい感じのモデルで」「必要なら強いモデルで」等）を根拠に選ばない。必要と判断したら起動前に停止し、`cheap` / `medium` ＋詳細指示では不足な理由と希望 tier / model を示して明示許可を得る。許可後のみ `scripts/worker-model --allow-explicit <tier>`（またはユーザーが明示指定した provider / model）を使い、許可根拠と許可範囲を台帳に記録する。許可なく `--allow-explicit` を使わない。
- **`local`（自宅 LLM）:** 前提の文脈が要らず task file だけで完結し、受け入れ条件を機械判定できる最小限の task だけにする。
- 選んだ tier と理由を台帳の `launch_tier` / `launch_tier_reason` に記録する。上位 tier / model を要するときは `explicit_model_permission_required` / `explicit_model_permission_basis` と `permissions.use_explicit_model_tiers` / `permissions.explicit_model_permission_basis` / `permissions.approved_explicit_models_or_tiers` も記録する。
- `~/.agents/skills/parallel-worktree-goose/scripts/worker-model --usage-url "${GOOSE_WORKER_USAGE_URL:-http://127.0.0.1:9477/usage.json}" --history "$history_file" <tier>` で候補を得る（明示許可を得た上位 tier / `explicit` 行を使うときだけ `--allow-explicit` を付ける）。history がなければ `--history` を省略する。exporter URL は環境変数で変更できるが、selector は認証なしの literal localhost HTTP のみ許し redirect / proxy / userinfo を使わない。
- 親は dispatch 時に provider / model / UTC 起動時刻と状態を台帳に記録し、状態変化時に更新する。選択前に分かる worker 情報から、私有 task directory の通常ファイルに history JSON `{"workers":[{"provider":"…","model":"…","startedAt":"2026-01-01T00:00:00Z","state":"active"}]}` を作る。`state` は `active` / `done` / `failed`。不明・不完全な場合は history を省略して推測しない。台帳とは別形式なので同一 path をそのまま渡さない。自動で全 session を収集したものではなく、実際に集めた範囲を報告する。
- 出力は TSV `tier provider model status note`。使用量と過去1時間の session 数・現在稼働数を加味した相対値は配分のための経験則で、消費予測ではない。同点は tier 表順。明示的に枠到達済みの候補は後回し。取得失敗・古い/欠けた情報は使用せず、使用量不可なら history、両方不可なら従来の表順。全候補 provider の使用量が揃わなければ使用量を一律に捨てる。各行の `note` と選択理由・時刻を台帳に残す。
- `status` は `ok`（custom provider の endpoint がその model を列挙した）、`unverified`（解決できたが応答可否は未確認）、`skip`（到達不能・解決不能・未許可の `explicit` 行・不明な policy 等）。selector は prompt を送らず認証情報も読まないが、従来どおり user の custom provider の model endpoint へ照会する（ただし未許可の `strong` / `frontier` や全行 `explicit` の tier は照会せずに exit 3）。実行前に意図された endpoint と接続権限を確認する。
- 出力の先頭から `skip` を除く最初の候補を probe する。`ok` も probe が必要（列挙は応答できる証拠ではない）。probe が明示的に失敗したら、その attempt を記録して今回の同 tier 候補順で次へ進む。pending/unknown のときは次へ進まず、再送もしない。全適格候補が尽きたら停止して相談する。`cheap` / `medium` の失敗や枠到達を理由に無許可で上位 tier や表にない model へ切り替えず、許可済みの上位 tier / model が失敗しても未許可の別モデルやさらに上位の tier（例: `strong` 許可から `frontier` へ）へ切り替えない。
- exit code の扱い:
  - exit 3: 明示的なユーザー許可が必要。停止してユーザーに確認し、無断で `--allow-explicit` を付けない。
  - exit 2: tier 表自体がない host では、`cheap`（および `medium` 希望時）は従来どおり既定の `gpt-6-luna` を使い、provider は設定中のものを help と起動画面で確認する。明示許可済みの `strong` / `frontier` は黙って別モデルに置き換えず確認する。tier 表はあるが `medium` が未定義なら `cheap` を使い（さらに分割・詳細化）、`strong` / `frontier` へ昇格しない。tier 表はあるが明示許可済みの上位 tier が未定義なら停止して相談する。
  - exit 1（全適格候補 skip）: 理由を記録して相談する。`cheap` / `medium` の候補が尽きても無許可で上位 tier へ昇格しない。
- tier 表は user が所有する。親は編集しない。model が廃止されて失敗したら、該当行と失敗内容を user に示し、修正を依頼する。
- **`local`（自宅 LLM）は worktree や session を壊す・消すことがある。** 実装、調査、判断、Git / worktree / session / process の操作や削除、cleanup は任せない。起動前に、未 commit の変更や消えて困るものがない専用 worktree であることを確かめる。完了報告を信用せず、worktree・branch・他の session が残っているかを親が実状態で確認する。
- `worker-model` は task の内容を判定しない。`cheap` など他の tier の候補に自宅 LLM が出ても、上の条件に合わない task では `skip` と同じ扱いで飛ばし、理由を台帳に残す。
- `local` は context が小さく、tool calling も弱い。`--no-profile` に必要最小限の builtin だけを付けて起動し、task file には前提をすべて書く。同時に動かす worker は、server が並列に処理できる数以下にする。
- 小さい model には明確な手順と停止条件を渡す。判断・設計が必要な task には能力に合う tier を選び、モデル名だけから能力を保証しない。

実行時 `goose session --help` と `goose run --help` を別々に確認し、各 flag がその command で本当に使えるか確認する。環境/version によって `--no-profile` の有無が異なり得るため、記憶や他環境のhelpを流用しない。CLI flag の受理や静的 provider 名だけでは実際の利用可否・認証・能力は証明されない。不確実な場合も即停止とはせず、親は英数字とハイフンだけの安全な run/attempt 識別子を使い、台帳に事前記録した一意名（例 `probe-<run>-<attempt>`）の新しい probe session で最小 safe probe を一度実施する。installed `goose run --help` で確認できた `--interactive --no-profile --model <model> --name <probe-name> --text <fixed harmless prompt>` を用い、`--no-session` は使わず結果をsession historyとIDで追跡する。no-profileで既定 extension を起動せず、builtin/tool/credentialアクセスなしで定型の無害な応答だけを要求する。成功はその時点で応答可能な証拠に限り、task sessionの能力証明とはしない。auth UI / extension待ちなら pending として状態を観測し、再送しない。probe名/ID、model/provider、CLI構文、時刻、成功/失敗/保留、観測根拠を台帳に記録し、prompt/result にsecretsがないことを確認する。provider/model 非対応または明示エラーなら、今回の同 tier 候補順で次の候補だけに進む。表にない fallback model へ切り替えず、候補が尽きたら停止して相談する。

認証/permission UI や extension 初期化が非同期なら状態を `pending/unknown` として観測・待機し、送信済みかもしれない task/probe は絶対に再送しない。timeout は失敗の証拠ではない。認証 UI への応答はユーザーに委ね、承認を迂回しない。拡張の問題が原因なら旧 session の turn と全書き込み process の停止、差分の保存、pane/session 状態を確認してからfallbackを選ぶ。`--no-profile` は実行環境の該当CLI helpで説明される範囲だけを前提とし、helpにない効果を公式仕様として断定しない。既存 session の `--resume` / fork で保存済みの extension state/config がどう扱われるかは、実help/信頼できる資料を確認し、必要なら安全に実測する。したがって extension 分離が必要なfallbackは、`--resume`/`--fork` せず新しい名前付きsessionを起動し、実helpにある `--no-profile` を付け、必要な最小の `--with-builtin <name>` のみ加える。組み込み名・必要性を推測せず、不要なら builtin も指定しない。fallback後も必要な実行能力を確認し、解決できなければ停止・記録する。

利用可能性が確認でき、task が必要とする能力が model の制約内と判断できる場合のみ本作業をdispatchする。task の受入条件と検証要求は worker/model が実行可能な範囲に限定し、必要なら境界を狭める、独立 task に分ける、または親が対応する。台帳には選択 model、根拠、制約、確認状態を残すが secrets / credentials は記録しない。

context は Goose session ごとの資源であり Herdr の `idle` / `working` から推測しない。usage meter が見える場合だけ値・model・時刻を記録し、なければ `unknown` とする。開始時に依存と規模を見て task / session の粒度を決め、独立した受け入れ条件のある成果だけを分け、密結合の作業は分割しない。子には必要な前提だけ渡す。

大きな節目や長い探索後に、task、branch / HEAD、変更要約、判断・未解決点、テスト結果、残作業を短く checkpoint する。meter がある場合は約 60% で checkpoint、約 75% または warning で広い追加作業を止め handoff する（目安）。`--fork` は履歴を複製し、単独では context を減らさない。`goose session --help` で `--resume` / `--fork` / `--edit` を確認し、`--fork --edit` で履歴を要点に整理できる場合のみ使う。逼迫時は task file と短い handoff で新 session を開始する。

切替前に旧 turn / 全書き込み process の停止、dirty/untracked 差分の保存、pane/session 実態を確認し、同一 worktree に writer を並行させない。checkpoint path と旧・新 session ID を台帳に残す。不明なら重複起動せず `unknown` として相談する。拡張の初期化/認証がblockerなら、既存 session に `--resume --no-profile` を付けても拡張が復元されないとは推測しない。実際の起動環境の `goose session --help` と `goose run --help` を読み、resumeでの拡張stateの扱いを確認・可能なら安全に実測する。`--no-profile` が session help に存在するなら構文が適合するsession commandに限って候補とするが、保存済みsession拡張stateを抑制するか未確認ならその目的のresumeに使わない。存在しない場合は session command に付けない。旧 writer停止・保存の確認後、run helpで対応を確認した場合は履歴を引き継がない新しい名前付き `goose run --interactive --model <selected> --no-profile --name <unique-fallback> --text <short-handoff>` を使える。必要な場合だけhelpで確認した個別 `--with-builtin <name>` を足す。profileを切った状態で必要なextension/toolがないなら、その不足を記録し停止する。

## Claude Code provider

Goose（1.61.0 で確認）は、turn の外で Claude Code が自動で始めた返答を正しく表示できない。

| provider | background 作業の完了後の返答 |
| --- | --- |
| `claude-acp`（推奨） | subagent は turn 内で完了まで待って表示された（adapter 0.107.0 / 0.119.2 で実測）。background の shell は待たずに turn が終わり（0.107.0 で実測）、その後の返答は失われ得る |
| `claude-code`（Goose では非推奨） | 最初の `result` 以降を読まず、返答は次の入力時に表示される。溜まっていた `result` で turn が終わるため、以降の返答が一つずつずれ得る |

- `claude-acp` には `claude-agent-acp` が必要。model は adapter が示す名前（例: `opus`）で指定する。一覧にない ID（例: `claude-opus-5-6`）はエラーになる。
- 予防: どちらの provider でも、worker の shell で `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1` を付けて Goose を起動する（例: `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1 goose session --provider claude-acp --model opus --name <unique-name>`）。subagent は turn 内で完了まで待つ。起動済みの session には効かない。
- subagent の実行中は画面に進捗が出ないことがある。`working` のまま静かなだけでは停止と判断せず、process と diff を確認する。
- background 実行を止めていない session の `done` / `idle` は、作業停止の証拠にならない。子 process と diff の変化も確認する。
- 返答が一つずつずれた疑いがあれば、task を再送しない。画面の返答がどの指示へのものかを照合し、ずれていれば差分を保存して旧 process の停止を確認した後、新しい session へ handoff する。

## Worktree / workspace / tab

既定は **1 独立 task = 1 worktree = 1 workspace、tab は分割しない**。作成前に既存 resource の所有者・HEAD・dirty / untracked / ignored files を確認し、stash / reset / checkout / clean で変更を消さない。親の未コミット変更に依存する task は方針を確認する。新規作成が許可された場合のみ、一意 branch と固定 base SHA を使い、`git check-ref-format --branch` で検証する。

現行 help で対応を確認した場合の例:

```bash
herdr worktree create \
  --cwd "/absolute/path/to/repo" \
  --branch "agent/task-a-unique" \
  --base "FULL_FIXED_BASE_SHA" \
  --label "task-a" \
  --no-focus
```

返却された path / ID のみを使い、作成後に Git root / HEAD / branch / dirty state と pane cwd / foreground / screen を確認し、続けて専用 Goose session を起動する。Herdr の worktree create 自体が Goose を起動するとは仮定しない。いずれかが失敗したら、成功済みの worktree / workspace / session の ID と状態を台帳に残して停止し、無断で既存資源を消さずに相談する。pane 分割はユーザーが対象と配置を明示した場合だけ行う。

## Goose 起動・指示送信

専用 root pane の cwd・owner・foreground が一致し、shell の通常入力待ちであることを確認してから、help に沿って一意の名前と確認済み model を指定して Goose session を起動する。既定は上記の usage / history を指定した `worker-model` で選んだ `cheap`（限定的に `medium`、ユーザー明示許可時のみ `--allow-explicit` を付けた上位 tier / 明示 override）の候補の `goose session --provider <provider> --model <model> --name <unique-name>`（tier 表自体がなければ `cheap` / `medium` 希望時に `--model gpt-6-luna`）。user 明示 override があればそれを使う。親 session が上位モデルで動いていることが多いため、`--provider` と `--model` の両方を必ず明示し、省略して親の既定モデルを継承させない（設定中の provider が model と合わない場合も最初の turn が失敗する）。provider/model の利用可否が確証できなければ、dispatch 前に `probe-<run>-<attempt>` のような名前で最小 safe probe を一度行い、ID/state/evidence を台帳へ記録する。実際の利用 model、provider、CLI flags を照合し、認証/UI・extension 初期化が非同期なら `pending/unknown` として待つ。送信結果不明やauth待ちでは同じprobe/taskを再送しない。明示エラー時は失敗attemptを記録し、今回の同 tier 候補順で次の許可済み候補があればそれを probe する。なければ停止する（無許可で上位 tier へ昇格しない）。task用sessionはprobe成功・必要能力確認の後に別途起動する。実環境 help で引数構文を再確認し、trust / permission UI を承認せず、`--trust-repository` を付けない。

起動後、hook が提供する pane の session ID または session 一覧・session 内表示を確認し、名前、worktree の実パス、pane、開始時刻と照合して、観測した実 ID を worktree / workspace / pane とともに親の台帳へ永続記録する。ID の取得・所有の照合ができなければ未知と記録して停止・相談する。名前や cwd だけで他 session を削除対象にしない。同じ worktree で handoff / fork により新 session を作ったときも、作成した全 session ID と所有を attempts に記録し、旧 session を上書きしない。

`agent prompt` は現行 help / server compatibility と対象 pane で利用可能と確認できた場合のみ使用する。fallback の `pane run` は Goose の通常入力欄だと画面で確認した専用 pane に、task file の安全な絶対 path を読む短文を一度だけ送る。shell や承認 UI に送ってはならない。本文を command に埋め込まず `eval` しない。task file が読めることを確認し、全 worker に割り当てを送ってから監視する。送信の直後に `sent/pending` を記録する。非同期 extension 初期化、auth UI、timeout、pane read 不在、プロンプトの反映が未確認なら送信結果を `pending/unknown` のまま観測・待機し、同じ task を再送しない。auth/permission UI はユーザーの操作待ちとして表示し承認を代行しない。送信/応答の重複がないとpane/session表示で照合できた後だけ状態を進める。

状態待ちには help で確認した `herdr agent wait <pane-or-agent> --timeout <milliseconds>`、出力待ちには `herdr pane wait-output <pane-id> --match ... --timeout <milliseconds>` を使う。既定の単回 timeout は15秒、上限30秒。timeout 後は pane / agent / process / cwd / session / diff を確認し台帳を更新する。続けて待つ前に他 worker の確認、レビュー、queue / 依存の整理、ブロッカー対応など管理作業を行い、timeout だけを繰り返さない。他にすることがなければ対象の状態・画面の観察と台帳更新を行い、前面で期限付き wait を再開する。ユーザーが完了までの遂行を求めたときは子の作業中に親の turn を終了せず、実行制限や本人の承認待ちなど継続できない場合は状態と次の確認手順を報告する。単回の長時間・無期限 wait は避ける。timeout は失敗・未送信の証拠ではなく、送信状態が不明なら再送しない。

## 進捗・復旧・レビュー

`working` は観測、`blocked` は介入待ち、`unknown` は判定不能。`idle` / `done` は turn 停止の観測で、process 終了・成功・テスト合格を意味しない。hook が blocked を報告しない場合があるため画面も確認し、承認・質問待ちはユーザーに確認する。調査は親が直接行うか許可された Herdr worker に割り当て、内部 subagent は使わない。同じ checkout を複数 writer に共有しない。

親の再開時は台帳だけに頼らず、pane owner / process、Goose session、cwd、worktree / branch / HEAD / dirty state を照合する。生存または状態不明の worker を重複起動しない。親は diff・受け入れ条件・実測テストをレビューして verified とし、統合が許可されていれば統合後も検証する。依存する次 task はレビュー後に新しい割当として dispatch する。

## Cleanup

`herdr worktree remove --help` に `--force` が表示されても、help が示すのはflagの存在だけであり、削除対象・差分への効果までは保証しない。`--force` を検討する際は、実行環境に適合した信頼できる資料または安全な実測で正確な挙動と対象範囲を確認し、根拠を記録する。確認できない場合は `--force` を使用せず、非force操作でも安全に進められなければ停止して相談する。CLI文書に記載されていないflagの意味や効果を公式仕様として断定しない。

cleanup は run の必須の追跡工程である。計画時にcleanup候補・保持候補・所有確認方法・保存先・許可範囲を台帳へ記し、worker の release / run の停止・中断・失敗時にも最終状態を確認する。これは削除権限ではない。ユーザーの一括cleanup依頼が worktree、対応する Goose session、run作成processの停止を明確に含む場合、同じ依頼を根拠に各対象を特定して台帳の `delete_worktrees` / `delete_owned_goose_sessions_with_worktree` / `stop_processes_created_by_this_run` を許可済みとして記録してよい。別質問を機械的に求めない。依頼が明示しない資源・操作や曖昧な範囲は許可されていないままにし、必要な点のみ尋ねる。実行は自分が作成した資源に限る。この skill の worktree / workspace 削除には、台帳で対応付けた、この run が作成した Goose session の記録削除を含める。既存・他者所有 session や、この run に属すると確認できない session は含めない。handoff / fork で作成した全 session は各 ID と所有を個別に照合する。worktree と Goose session は別資源であり、片方の削除はもう片方を自動削除しない。

1. 台帳と実物を突き合わせ、cleanup ごとに owner / process 状態、worktree / workspace / session ID、変更・ignored / untracked files、commit / export / remote 保存先、open PR、予定する削除・保持、不明点を調べる。異常終了で pane がない場合も session record や child process の残存を別途確認し、release / pane close を終了証拠とみなさない。対象・内容が不明なら止める。変更や session は消す前に差分・内容・保存先を提示し、保存（export / commit / remote PR 等）と破棄を明確に分ける。
2. worktree path・workspace・全 session ID と永久削除など破壊的操作を具体的に提示し、明確な一括 cleanup 依頼がこの範囲を包含するときは、同じ明示依頼を根拠として `delete_worktrees` / `delete_owned_goose_sessions_with_worktree` / `stop_processes_created_by_this_run` を台帳に記録してよい。必要のない追加確認を機械的に求めない。依頼が一部操作を含まない/範囲不明なら該当権限だけ未許可のままにし、不明点に限って確認する。確認拒否・対象不明・ID 欠落時は削除せず相談する。branch、task file、log、pane/tab/layout、remote branch / PR は一括依頼が明示的に含まない限り削除・closeしない。
3. process 停止・session と worktree の対応・dirty / untracked / 必要な ignored files・commit の保全先を実物で再確認する。差分ごとに内容・重要度・保存先候補を提示し、保存/退避と破棄を分けてユーザーの判断を得て台帳に記録する。明示的な破棄承認がない dirty/untracked/ignored change は保持し、worktree removal の前提を満たさなければ止める。ユーザーが該当差分の破棄を明確に承認した場合でも、承認対象と実際の対象が一致し、かつ `--force` の正確な挙動・対象範囲を信頼できる資料または安全な実測で確認できた場合に限り、worktree-aware remove の `--force` を使用できる。flagの存在を示すhelpだけでは挙動確認にならない。確認できない場合はforceを使わず停止して相談する。`--force` は承認対象に限り、未確認を無視したり承認範囲外のデータを消したりしない。明示的破棄承認がない対象ではforceを使わない。`git clean` / reset は使わない。親がこの run で起動した対象 worker process は台帳に記録された停止許可と所有・対象の再確認が揃った場合のみ穏当な停止を依頼できる。既存 user resource や親自身の稼働中 session は無断停止・削除しない。Goose の削除確認をユーザーが対話できる環境で行えることも確かめる。作業終了だけでは session 記録は消えない。
4. 実環境の help と session 一覧で各 ID を再照合する。確認済み範囲だけをhelpで確かめたworktree-aware Herdr操作で削除し、Git と Herdr の両方で成功を確認する。失敗または結果不明なら session は削除せず、実状態を調べて台帳に残す。
5. その後、確認済み ID ごとに `goose session remove --session-id <ID>` を実行し、Goose が求める対話確認をユーザーに委ねる。名前・正規表現・cwd による広い一括削除、SQLite の直接編集、自動での確認迂回はしない。session 一覧から各 ID が消えたことを確認する。キャンセル・失敗・結果不明なら残存 ID と worktree 削除済み状態を台帳に記録し、再試行前に照合する。2つの操作は原子的ではなく、途中失敗時に worktree を自動復元したり別資源を消したりしない。
