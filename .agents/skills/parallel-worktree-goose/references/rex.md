# Rex で実施する場合の手順

[SKILL.md](../SKILL.md) の責務・許可・検証・cleanup の原則と、[orchestration.md](orchestration.md) の計画、台帳、model / context、復旧、レビューの節はそのまま適用する。ここでは Herdr の操作に当たる部分だけを Rex に置き換える。`herdr` コマンドは使わない。

「実測」は Rex server build 2522 / goose 1.61.0 (macOS) での観測。版が違えば help と実状態を優先する。

## 前提

- `REX_BLOCK` が設定され、`rex whoami --json` が現在の session を返すことを確認する。どちらかを満たさなければ Rex を操作せず、Rex のタブから再依頼するよう伝える。
- 使う subcommand の `--help` を読む。`rex skill show` は Rex 公式の agent 向けガイド。
- server の再起動・停止、`init.lua` やアプリ設定の変更、Remote Control の有効化は無断で行わない。`rex kill` は session 内の全 program を終了させる。
- 対象は常に完全な ID で指定する。label は重複し得る（同名 session も作れる）。自分の block (`$REX_BLOCK`) へは入力を送らない。

| Herdr | Rex |
| --- | --- |
| workspace | session（既定では作らず、親と同じ session を使う） |
| tab | window（`rex window …`） |
| pane | block（`rex block …`） |
| `worktree create` | 相当なし。`git worktree add` と `rex window new` の2操作 |
| `agent wait` / `agent get` | `rex block call -b ID program_status` を期限付きで確認 |
| `pane run` | `rex send` と `rex send-key enter` |
| `pane read` | `rex capture -b ID --trim` |

既定は **1 独立 task = 1 worktree = 1 window（分割しない）と専用 Goose session**。`rex split` はユーザーが対象と配置を明示した場合だけ使う。

## Worktree と window の作成

作成が許可された場合だけ、一意な branch と path、固定 base SHA で行う。

```bash
git check-ref-format --branch "$branch"
git worktree add -b "$branch" "$worktree" "$base_sha"
test -d "$worktree" || exit 1
created=$(rex window new "$label" -c "$worktree" --focus=false --json) || exit 1
window_id=$(printf '%s' "$created" | jq -er '.window_id')
block_id=$(printf '%s' "$created" | jq -er '.block_ids[0]')
rex block call -b "$block_id" process | jq '.foreground | {pid, name, cwd}'
```

- **存在しない `-c` はエラーにならず、home directory で shell が起動する**（実測）。`process` の `foreground.cwd` が worktree の実 path と一致するまで何も送らない。macOS では `/tmp` が `/private/tmp` になるので `pwd -P` の結果と比べる。
- worktree 作成と window 作成は原子的ではない。片方が失敗したら、できた資源を台帳に残して相談する。timeout 時は `rex window ls --json` を確認してから再試行を判断する。
- worktree の Git root / HEAD / branch / dirty state も確認する。

## Goose の起動

shell の入力待ちを `rex capture` で確認してから起動する。window の program として直接起動せず shell から起動すると、Goose 終了後も shell が残り状態を調べられる。

```bash
rex send -b "$block_id" "goose session --provider $provider --model $model --name $session_name" &&
  rex send-key -b "$block_id" enter
```

- provider が `claude-acp` または `claude-code` なら、先頭に `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1 ` を付けて起動する（[理由](orchestration.md#claude-code-provider)）。
- 値は親が決めた英数字・ハイフン・下線だけの識別子に限る。Issue 由来の文字列を入れない。
- **`--provider` と `--model` の両方を必ず明示する。** `--provider` を省くと設定中の provider に送られ、別 provider の model 名なら最初の turn が 404 で失敗する（実測）。`--model` を省いても親の既定モデル（上位モデルの可能性あり）が継承される。起動画面の `new session · <provider> <model>` を照合する。
- 起動画面の2行目に実際の session ID と cwd が出る。`goose session list -f json` の `id` / `name` / `working_dir` と一致することを確かめて台帳に記録する。
- 子起動前に親 Rex session の完全な ID と label を控え、子起動後・終了後に同じ ID を再確認する。子の起動 hook が共有 session の label を変えることがある。別の人や同時作業による改名の可能性がある場合は勝手に戻さず報告する。今回の子による変更と確認でき、元の label への復元が許可された場合のみ対象 ID を指定して戻す。勝手に別 session を作る、設定・hook を変更する、未確認の変更を上書きすることはしない。
- `process` の `foreground.name` が `goose`、`program_status` が `idle` になったことを確認する。**入力欄が出ることは model が使えることの証拠ではない**。不確かなら [safe probe](orchestration.md#model-context-and-handoff) を先に行う。

## 指示の送信

`program_status` が `idle` または `done` で、画面が Goose の通常入力欄のときだけ、task file の絶対 path を読むよう頼む固定文面を一行で一度だけ送る。

```bash
rex send -b "$block_id" "Read $task_file and follow it exactly. Stop when it is done." &&
  rex send-key -b "$block_id" enter
```

- `rex send` は文字をそのまま入力するだけで Enter を押さない。文中の改行は途中送信になり得るため、一行にする。
- `working` 中は送らない。次の turn として扱われない（実測）。shell、承認 UI、認証 UI にも送らない。
- 送信後に `working` へ変わったことを確認し、台帳を `sent` にする。変化が見えなければ `pending/unknown` とし、画面と process を照合するまで再送しない。

## 状態の確認

```bash
rex block call -b "$block_id" program_status | jq -r '.records[] | [.state, .kind // "-"] | @tsv'
rex capture -b "$block_id" --trim | tail -n 60
```

| `state` | 意味と対応 |
| --- | --- |
| `working` | turn の実行中。長時間続くこともあり、timeout は失敗の証拠ではない |
| `blocked` | 承認・質問・認証待ち（`kind`）。ユーザーに伝え、代行しない |
| `done` / `idle` | turn の停止。**指示どおり実行した証拠ではない**（作業せずに `done` になる例を実測） |
| `error` | provider / model / 利用上限などの失敗。画面を読んで記録する。替えるのは今回の同 tier 候補順で次の許可済み候補だけにし、未許可の上位 tier へ昇格しない（[model の選び方](orchestration.md#model-context-and-handoff)） |
| record なし | Goose が終了したか未報告。`process` の `foreground.name` を確認する |

- 状態だけに頼らず画面も見る。`blocked` にならず承認待ちになる可能性を除外しない。
- 1回の待機は既定15秒、最大30秒。数秒おきに `program_status` を確認し、期限後は process / cwd / 画面 / diff を確認して台帳を更新し、次の待機に入る。他に管理作業がなくても観察・記録の後に期限付き前面監視を続け、子の完了後に親が自動再開すると約束して turn を終えない。本人の承認待ちや実行制限などで続行できない場合は、最後の状態と次の確認方法を報告する。
- `rex wait` は block や program の**終了**を待つもので、turn の完了待ちには使えない。
- shell helper の `ask-pane` は対話用で既定10分待つ。worker の監視には使わない。

## 中断・復旧

- `rex send-key -b ID ctrl+c` は Goose 側の実行中 turn の中断を要求するが、Claude ACP 側やその子 process の停止を保証しない。中断後に provider が応答しなくなる場合もある。送信前に許可・所有を確認し、中断後は process・画面・差分を観測する。停止が不明なら新 worker を同じ worktree に重複起動しない。安全に停止・差分保存できたことを確認し、必要なら短い handoff file から別 session を起動する（未確認なら相談）。入力待ちでの終了方法も実際の Goose help を確認する。
- Rex アプリを閉じても server と worker は動き続ける。server の再起動後、layout は戻るが Goose は再開されず同じ directory の shell になる。台帳の session ID で照合し、旧 process がないことを確かめてから再開を判断する。
- 親の再開時は `rex window ls --json`、各 block の `process`、`goose session list -f json`、`git worktree list --porcelain` を台帳と照合する。

## Cleanup

[orchestration.md の Cleanup](orchestration.md#cleanup) の許可・所有・差分保全の条件をすべて満たした後、次の順で行う。Rex と Git は別操作なので、各段階の成功を確認してから進む。

1. Goose を `/exit` で終了し、`foreground.name` が shell に戻ったこと、他の子 process がないことを確認する。
2. 差分・untracked・ignored files を再確認し、`git worktree remove "$worktree"` を実行する。拒否されたら止めて相談し、`--force` を自動で足さない。
3. `git worktree list --porcelain` で削除を確認した後、この run が作った window だけを `rex window close "$window_id"` で閉じる。window を閉じると中の program も終了するため、手順1より先に行わない。layout を閉じる許可がなければ残す。
4. 確認済み ID ごとに `goose session remove --session-id <ID>` を実行し、対話確認はユーザーに委ねる。

親の window、既存の window / session、所有を確認できない block は閉じない。`rex kill` は、この run が作った session で、かつ終了が許可された場合だけ使う。
