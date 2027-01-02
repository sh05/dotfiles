# Rex で実施する場合の手順

[SKILL.md](../SKILL.md) の原則と [orchestration.md](orchestration.md) の計画・台帳・model・context・復旧・レビュー・cleanup 条件は共通。ここでは Herdr 操作だけを Rex に置き換える（`herdr` は使わない）。

「実測」は Rex server build 2522 / goose 1.61.0 (macOS)。版が違えば help と実状態を優先する。

## 前提

- `REX_BLOCK` が設定され、`rex whoami --json` が現在の session を返すことを確認。満たさなければ操作せず Rex タブから再依頼するよう案内する。
- 使う subcommand の `--help` を確認する（公式ガイド: `rex skill show`）。
- server 再起動 / 停止、`init.lua`・アプリ設定・Remote Control の無断変更は禁止（`rex kill` は session 内全 program を終了）。
- 対象は完全な ID で指定（label は重複し得る）。自分の block（`$REX_BLOCK`）へ入力を送らない。

| Herdr | Rex |
| --- | --- |
| workspace | session（既定では親と同じ session） |
| tab | window（`rex window …`） |
| pane | block（`rex block …`） |
| `worktree create` | `git worktree add` + `rex window new` の 2 操作 |
| `agent wait` / `agent get` | `rex block call -b ID program_status` |
| `pane run` | `rex send` + `rex send-key enter` |
| `pane read` | `rex capture -b ID --trim` |

既定は **1 独立 task = 1 worktree = 1 window（分割しない）+ 専用 Goose session**。`rex split` は対象・配置明示時のみ。

## Worktree と window の作成

作成許可がある場合のみ、一意な branch / path と固定 base SHA で行う。

```bash
git check-ref-format --branch "$branch"
git worktree add -b "$branch" "$worktree" "$base_sha"
test -d "$worktree" || exit 1
created=$(rex window new "$label" -c "$worktree" --focus=false --json) || exit 1
window_id=$(printf '%s' "$created" | jq -er '.window_id')
block_id=$(printf '%s' "$created" | jq -er '.block_ids[0]')
rex block call -b "$block_id" process | jq '.foreground | {pid, name, cwd}'
```

- **存在しない `-c` はエラーにならず home directory で起動する**（実測）。`foreground.cwd` が worktree 実 path（macOS は `pwd -P`）と一致するまで何も送らない。
- 2 操作は非原子。片方失敗時は成功済み資源を台帳記録し相談。timeout 時は `rex window ls --json` を確認する。Git root / HEAD / branch / dirty state も照合する。

## Worker（Goose / agy）の起動

shell の入力待ちを `rex capture` で確認してから起動する（終了後に shell を残すため window program として直接起動しない）。

```bash
# Goose worker
rex send -b "$block_id" "goose session --provider $provider --model $model --name $session_name" &&
  rex send-key -b "$block_id" enter

# agy worker（provider = agy。専用・clean 確認済み worktree のみ。probe では --dangerously-skip-permissions なし）
rex send -b "$block_id" "agy --dangerously-skip-permissions --model $model" &&
  rex send-key -b "$block_id" enter
```

- `claude-acp` / `claude-code` は先頭に `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1 ` を付ける（[理由](orchestration.md#claude-code-provider)）。
- `agy` の safe probe・監視・cleanup の詳細は [orchestration.md](orchestration.md#antigravity-cli-agy-worker)。`agy` では `program_status`（OSC 7501）を前提にせず、`rex capture`・`process`・`git diff` で確認する。
- 値は英数字・ハイフン・下線のみ（Issue 由来文字列は禁止）。
- **`--provider` と `--model` の両方を必ず明示**（`agy` も `--model` 省略禁止。省略すると親既定モデル継承や 404 の原因になる）。Goose は起動画面の `new session · <provider> <model>` を照合する。
- 起動画面 2 行目の session ID / cwd が `goose session list -f json` と一致することを確認して台帳記録する。
- 親 Rex session の ID / label を起動前に控え、起動後・終了後に再確認する。子の hook が共有 session の label を変えることがあるため、無断で戻さず今回の子による変更と確認・復元許可がある場合のみ ID 指定で戻す。
- `foreground.name` が `goose`、`program_status` が `idle` でも model 応答可否は未証明。不確かなら先に [safe probe](orchestration.md#model-context-and-handoff) を行う。

## 指示の送信

`program_status` が `idle` / `done` で画面が通常入力欄のときだけ、一行の固定文面を 1 度だけ送る（改行は途中送信になり得る）。

```bash
rex send -b "$block_id" "Read $task_file and follow it exactly. Stop when it is done." &&
  rex send-key -b "$block_id" enter
```

- `working` 中・shell・承認 / 認証 UI には送らない。
- 送信後に `working` へ変わったら `sent`。見えなければ `pending/unknown` とし、画面と process 照合まで再送しない。

## 状態の確認

```bash
rex block call -b "$block_id" program_status | jq -r '.records[] | [.state, .kind // "-"] | @tsv'
rex capture -b "$block_id" --trim | tail -n 60
```

| `state` | 対応 |
| --- | --- |
| `working` | 実行中。timeout は失敗・未送信の証拠ではない。再送しない |
| `blocked` | 承認・質問・認証待ち。**即停止**してユーザーへ伝え、代行や継続約束をしない |
| `done` / `idle` | turn 停止の観測のみ（作業未実施で `done` になる例あり）。diff / test を確認 |
| `error` | 画面を読んで記録。同 tier 候補順の次の許可済み候補だけ試す（無許可昇格禁止） |
| record なし | 終了または未報告。`process` の `foreground.name` を確認 |

- 状態だけでなく画面も確認する。1 回の待機は既定 15 秒・上限 30 秒。期限後は process / cwd / 画面 / diff を確認・台帳更新し、完了までの遂行依頼中は前面監視を続ける（承認待ちや実行制限で続行不能なら即停止・報告）。
- `rex wait` は終了待ち、`ask-pane` は対話用（既定 10 分）のため worker 監視には使わない。

## 中断・復旧

- `rex send-key -b ID ctrl+c` は Claude ACP 側や子 process 停止を保証せず応答停止もあり得る。許可・所有確認後に使い、process・画面・差分を観測。停止不明なら重複起動しない。
- アプリを閉じても server / worker は継続。server 再起動後は layout が戻っても Goose は shell になるため、旧 process 不在を確認して再開判断する。
- 親再開時は `rex window ls --json`、`process`、`goose session list -f json`、`git worktree list --porcelain` を台帳と照合する。

## Cleanup

[orchestration.md の Cleanup](orchestration.md#cleanup) の許可・所有・差分保全条件を満たしてから順に実行する。

1. Goose / `agy` を `/exit` で終了し、`foreground.name` が shell に戻り子 process がないことを確認。
2. 差分・untracked・ignored を再確認し `git worktree remove "$worktree"`（拒否されたら停止・相談、`--force` を自動で足さない）。
3. `git worktree list --porcelain` で削除確認後、この run が作った window だけ `rex window close "$window_id"`（手順 1 より前に閉じない。許可なしなら残す）。
4. Goose worker のみ、確認済み ID ごとに `goose session remove --session-id <ID>`（対話確認はユーザーへ。`agy` worker には実行しない）。

親 window・既存 window / session・所有不明 block は閉じない。`rex kill` はこの run 作成の session かつ終了許可時のみ。
