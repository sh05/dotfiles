---
name: parallel-worktree-goose
description: >-
  Coordinate parallel tasks in isolated Git worktrees and Goose sessions using Herdr or
  Rex, including planning, worker monitoring, progress reporting, and cleanup. Use when
  parallel Goose work is requested or appropriate, or when the user requests Herdr or Rex.
  Herdr operations require HERDR_ENV=1; Rex operations require REX_BLOCK.
---

# parallel-worktree-goose

並行 Goose 作業が依頼された場合や適切な場合、または Herdr / Rex が明示された場合に使う。親 Goose は計画・worker 調整・レビューを担い、専用 pane で起動した独立した子 Goose session は割り当て範囲を実装する。依存・競合のある作業は直列化する。並行化が不要なら直接作業する。

**内部 subagent 禁止:** 親・子とも Goose の `delegate` などの内部 subagent を起動・再開しない。調査も例外ではない。親が直接調査するか、許可された worktree の専用 Goose session に割り当てる。Herdr / Rex の独立した Goose session は内部 subagent ではない。

**Claude Code を使う provider（`claude-acp`、非推奨の `claude-code`）:** `claude-acp` を優先する。どちらでも Claude Code 自身の subagent（Agent / Task）、background 実行、完了通知や予約による自動再開も使わない。Goose は turn 中の Claude Code の出力しか表示しないため、turn 終了後の返答は遅れるか失われ、`done` でも作業が続いていることがある。親は「完了したら知らせます」と turn を終えず、期限付きの前面コマンドで確認する。詳細は [references/orchestration.md](references/orchestration.md#claude-code-provider)。

## Herdr と Rex の選択

操作の前に環境変数だけを見て決める。選ばなかった側のコマンドは status / list も含めて実行しない。

| 環境 | 使うもの |
| --- | --- |
| `HERDR_ENV=1` のみ | Herdr。以下の手順と [references/orchestration.md](references/orchestration.md) |
| `REX_BLOCK` のみ | Rex。[references/rex.md](references/rex.md) を先に読み、以下の Herdr 操作をその対応に置き換える |
| 両方 | 片方は継承された値の可能性がある。ユーザーが指定した方を使い、指定がなければ確認する |
| どちらもなし | 操作せず、Herdr または Rex の中から再依頼するよう伝える |

ユーザーが指定した方の環境がなければ、黙ってもう一方に替えず、その旨を伝えて確認する。

## 親の責務

- 依存、受け入れ条件、変更範囲、許可を決め、task file と親専用の台帳を用意する。複数依頼は bounded task に分解し、曖昧さ・共通ファイル・依存を整理してから割り当てる。親が先に調査・設計を済ませ、対象ファイル / シンボル、実装方針・不変条件・既存パターン、非目標、受け入れ条件、検証コマンド、停止条件を具体的に task file へ書き下ろし、設計の曖昧さを子へ投げない。
- 一 worker につき一 task を割り当て、`max_workers` を超える項目は queue に残す。既定は同時 2、必要なら 3 を目安にし、より増やす前にユーザーと利用枠・共有資源を確認する。task file に停止条件を書き、子は完了報告後に親のレビューと新しい割当を待つ。
- 台帳に依存・queue・担当・状態・次の行動・worktree / pane / session ID・検証結果を記録する。実際の pane / process / cwd / session と照合し、ユーザーの進捗質問には最新の状態・ブロッカーを答える。
- 子の作業中に親が最終応答で turn を終えると、子の完了は親への自動通知や自動再開を意味しない。ユーザーが完了までの遂行を求め、作業中の子がいる間は、親も前面で監視・レビューを続ける。「完了次第確認します」とだけ言って入力待ちに戻らない。短時間 wait の timeout 後は状態・画面を観察して台帳を更新し、他に管理作業がなくても期限付き wait を再開する。この観察・記録は次の待機前に行う管理作業であり、盲目的に timeout だけを連続させない。各 wait の上限は維持する。
- 本人の入力・承認が必要、ユーザーが中断を求めた、実行時間や turn の制約で継続できない場合は止まり、子がまだ動作中か不明か、最後の観測、次の確認手順を明記する。自動で続行・通知すると約束しない。worker に再送・再起動しない。
- 子の diff・受け入れ条件・テストを確認してから検証済みとする。stacked PR の base / 統合順を管理し、commit / push / PR / merge は許可された範囲だけ行う。

## 子 session の model と context

子 session の provider / model は具体名でなく tier で選ぶ。**基本・既定は `cheap`** とし、親が設計と具体的な実装手順を詳細に task file へ書き下ろして回す。**たまに `medium`** を使うのは、分割・詳細化してもなお中程度の複雑さや複数ファイル整合が要る限定的な task だけであり、そこでも親が詳細に指示を書く（既定にはしない。tier 表に `medium` が未定義（exit 2）なら `cheap` を使い、上位 tier へ昇格しない）。**`strong` / `frontier` などの上位 tier、および上位・高コストモデルの直接指定（override）は、ユーザーからその利用について明示的な許可がある場合のみ指定可能。** 親の判断だけで選ばず、「いい感じのモデルで」「必要なら強いモデルで」等の曖昧な表現を許可とみなさない。必要と判断したら起動前に停止し、`cheap` / `medium` ＋詳細指示では不足な理由と希望 tier / model を提示して明示的な許可を得る。許可後のみ `scripts/worker-model --allow-explicit <tier>`（または許可された具体 model）を使い、許可根拠と範囲を台帳に記録する。`local`（自宅 LLM）は文脈が要らない最小限の機械的 task だけに限り、worktree や session を壊す・消すことがあるため、実装・調査・判断や Git / worktree / session / process の操作・削除を任せない。親が設計を詰めて task を具体化し、能力の制約も確認する。`scripts/worker-model` は user 所有の tier 表（`~/.config/goose/worker-tiers`）の候補を解決する。利用可能な localhost 使用量と直近・稼働中の子の偏りを使い同じ tier 内で選び、利用できなければ偏りのみ、両方なければ表順に戻る。明示的失敗時は選択済みの同 tier 候補順に進むことを user の事前許可とみなすが、`cheap` / `medium` の失敗や枠到達を理由に無許可で上位 tier や表にない model へは切り替えず、許可済みの上位 tier / model が失敗しても未許可の別モデルやさらに上位の tier へ勝手に切り替えず停止して相談する。選択と切替の理由を台帳と報告に残す。tier 表がない（exit 2）host では `cheap`（および `medium` 希望時）は従来どおり `gpt-6-luna` を既定とする。user の明示的 model override を最優先する（親 session は変更しない）。親 session が上位モデルで動いていることが多いため、子起動時は help にあれば `--provider` と `--model` の両方を必ず明示し、省略して親の既定モデルを継承させない。実 help に沿って provider/model が不確かなときは名前付きの最小 safe probe を一度行い、成功はその時点で応答可能なことだけを確認した証拠として記録する。非対応・認証失敗なら今回の同 tier 候補順で次の候補へ進み、候補が尽きたら停止して相談する。非同期拡張/auth UI は `pending/unknown` とし、送信済みの可能性がある probe/task を再送せず、認証判断をユーザーに委ねる。拡張初期化が阻害する場合、旧 writer 停止と差分保存の確認後に、`goose run --help` で確認した構文によるresume/forkしない新しい名前付き `goose run --interactive --no-profile` と必要最小限のhelp確認済みbuiltinだけを使うfallbackを検討する。session helpにないflagをsession commandに付けない。既存 session への `--resume --no-profile` は、実helpでそのcommand対応を確認し、拡張stateの復元を実測できた場合だけ候補とする。復元抑制が未確認なら使わず、helpにflagがなければsession commandに付けない。task 要件は model 能力・限界に合わせる。手順は [references/orchestration.md](references/orchestration.md#model-context-and-handoff)。

開始前に task の依存・規模・検証量を見積もり、独立した成果だけを分ける。worktree はファイル、Goose session は会話 context の境界。Herdr の `idle` / `working` から context 使用量を推測せず、meter が確認できない場合は `unknown` とする。

大きな節目で短い checkpoint を取る。meter があれば約 60% で checkpoint、約 75% または client warning で広い作業を止めて handoff する（目安）。`--fork` は履歴を複製し context を空にしない。`--fork --edit` が実際の help で確認でき、履歴を要点に整理できる場合のみ使う。それ以外は task file と短い handoff で新 session を始め、同じ worktree の旧 writer が停止し変更が保存されたことを確かめてから切り替える。詳細は [references/orchestration.md](references/orchestration.md#model-context-and-handoff)。

## 実施

1. 上の表で Herdr / Rex を決める。`HERDR_ENV=1` でなければ Herdr の状態取得・操作をせず、`REX_BLOCK` がなければ Rex の操作をしない。
2. 実行環境の `herdr`（Rex では `rex`）/ `goose` help と status を確認する。構文や機能を推測せず、設定・認証・承認・server を無断変更しない。model / 拡張利用が不確かなら、明示的認証エラー等がない限り、help に沿った名前付き最小 safe probe を一度実施し、結果と attempt を台帳へ記録する。
3. repo 指示・Git 状態・依存・既存 worktree / pane の所有と差分を確認する。新規作成が許可された場合だけ、一意な branch と固定 base で worktree / workspace を作り、返却された専用 root pane で Goose session を起動する。実際の session ID を取得・照合して台帳に記録し、不明なら停止する。作成と起動は別操作であり、原子的ではない。失敗時も作成済み資源を記録して相談する。
4. task file を全 checkout / Git metadata の外に置き、必要な情報、許可範囲、受け入れ条件、検証・停止条件だけを渡す。Issue 本文を shell / branch / path に展開しない。
5. 状態待ちには `agent wait`、文字列待ちには `pane wait-output` を使う（Rex では `program_status` と画面を期限付きで確認する）。既定の単回 timeout は15秒、最大30秒。timeout 後は実状態を確認・記録し、管理作業をせず timeout だけを繰り返さない。送信・稼働が不明なら再送や重複起動をしない。idle / done は成功の証拠ではない。

既定は **1 独立 task = 1 worktree / workspace と専用 Goose session、分割しない tab**。cleanup は run の必須な追跡工程だが、削除や停止の許可を自動で意味しない。明確な一括cleanup依頼がworktree/session/processを包含する場合、同じ許可を各権限欄に記録し、不要な追加質問を避ける。差分を確認して保存/破棄を決める。破棄承認があっても`--force`は信頼できる資料/安全な実測で正確な挙動と対象範囲を確認できた場合だけ使用し、helpにflagがあるだけなら使わず相談する。詳細は [references/orchestration.md](references/orchestration.md#cleanup)。詳細な作成・送信・復旧・cleanup 手順は [references/orchestration.md](references/orchestration.md)。worker 指示と台帳の例は [templates/worker-task.md](templates/worker-task.md)、[templates/run-registry.json](templates/run-registry.json)。
