<p align="center"><img src="Resources/AppIcon-1024.png" width="128" alt="AgentDock のアイコン"></p>

<h1 align="center">AgentDock</h1>

<p align="center">ローカルの AI コーディングエージェントの状態をひと目で確認できる macOS メニューバー / Windows タスクトレイのウィジェット<br>誰が作業中か、どこまで進んだか、誰があなたの承認を待っているか</p>

<p align="center"><a href="README.md">中文</a> · <a href="README.en.md">English</a> · 日本語</p>

<p align="center"><a href="https://github.com/A1ice17/AgentDock/releases/latest/download/AgentDock-reel.mp4"><img src="docs/reel.webp" width="800" alt="AgentDock プロモーション動画のプレビュー"></a><br><sub><a href="https://github.com/A1ice17/AgentDock/releases/latest/download/AgentDock-reel.mp4">▶ クリックで高画質の完全版を再生（34 秒 MP4）</a></sub></p>

---

Claude Code、Codex、Gemini CLI……と複数のセッションを同時に開いていると、どれが確認を待っていて、どれが終わったのか分かりにくくなります。AgentDock はそれらをメニューバーと小さな常に最前面のウインドウにまとめます：

- **対応待ち**：シャンパン色のハイライト、メニューバーのアイコンが跳ねる、ポップアップと通知音。一部のエージェントはポップアップからそのまま「承認 / 拒否」できます
- **作業中**：白。カードの下端の細い進捗ラインがステップごとに伸び、今のステップを表示します
- **完了**：小さなバナーを表示し、4 秒後に自動で消えます
- カードをクリックすると、そのセッションが動いているターミナルに戻ります

すべてローカルで動作します。エージェントは hook 経由で `127.0.0.1:47321` にイベントを送ります。ネット接続もデータのアップロードもしません。

## 対応エージェント

| エージェント | セッション状態 | 進捗報告 | AgentDock で承認 |
|---|:-:|:-:|:-:|
| Claude Code | ✓ | ✓ | ✓ |
| Codex（CLI とデスクトップアプリ） | ✓ | ✓ | ✓ |
| Qwen Code | ✓ | ✓ | ✓ |
| Gemini CLI | ✓ | ✓ | |
| Kimi Code | ✓ | ✓ | |
| DeepSeek Harness | ✓ | ✓ | |
| Google Antigravity | ✓ | ✓ | |
| Cursor | ✓ | ✓ | |
| GitHub Copilot CLI | ✓ | ✓ | |
| OpenCode | ✓ | ✓ | |
| WorkBuddy（Tencent） | ✓ | ✓ | ✓ |
| ZCode（Zhipu） | ✓ | ✓ | ✓ |
| 自作のエージェント / ハーネス | ✓ | ✓ | |

- **セッション状態**：各エージェント公式の hook の仕組みから「開始・ツール呼び出し・確認待ち・終了」などのイベントを受け取ります
- **進捗報告**：ローカルの MCP ツール `report_progress` を入れると、エージェント自身が「何ステップ目 / 全何ステップ」を報告します
- Cursor、Copilot CLI、Qwen Code、OpenCode、Antigravity、WorkBuddy、ZCode の対応は公式ドキュメントに沿って実装し、模擬イベントでテスト済みですが、実際のセッションでの検証はまだ十分ではありません。問題があれば issue をお願いします

## インストール

### エージェントにインストールしてもらう

Claude Code や Codex など、使っているコーディングエージェントに次の一文を送ってください：

```
AgentDock をインストールして：https://github.com/A1ice17/AgentDock/blob/main/docs/install-with-agent.md の手順に従って。
```

エージェントが接続するエージェントを確認してから、ダウンロード・インストール・接続を行い、結果を報告します。

自分で 1 行のコマンドを実行することもできます（`--connect auto` はこのコンピューターにある全エージェントを接続、`--mcp` は進捗報告も接続。オプションなしならインストールのみ）：

```bash
# macOS
curl -fsSL https://raw.githubusercontent.com/A1ice17/AgentDock/main/scripts/install.sh | bash -s -- --connect auto --mcp
```

```powershell
# Windows（PowerShell）
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/A1ice17/AgentDock/main/scripts/install.ps1))) -Connect auto -Mcp
```

### 手動インストール

**ダウンロード**：[Releases](https://github.com/A1ice17/AgentDock/releases) から `AgentDock-<バージョン>-macos-universal.zip`（Apple シリコンと Intel の両対応）をダウンロードし、解凍した `AgentDock.app` を「アプリケーション」に移動します。macOS 14 以降が必要です。

アプリは公証されていないため、初回は「開発元を検証できません」と表示されます。ウイルスの警告ではなく、Apple が開発者を確認できていないという意味です：
- **macOS 15 以降**：一度ダブルクリックしてブロックされたあと、「システム設定 → プライバシーとセキュリティ」を開き、下のほうの「このまま開く」をクリックしてパスワードで確認します
- **macOS 14**：Finder で `AgentDock.app` を右クリック →「開く」、ダイアログでもう一度「開く」を選びます

上の 1 行コマンドでインストールした場合、この表示は出ません。このリポジトリの Releases からダウンロードしたときだけ許可してください。

**自分でビルドする**：macOS 14 以降と、Xcode または Command Line Tools（Swift 5.10 以降）が必要です。

```bash
git clone https://github.com/A1ice17/AgentDock.git
cd AgentDock
./scripts/build-app.sh          # build/AgentDock.app を生成
open build/AgentDock.app
```

初回起動時はようこそガイドが表示され、言語の選択、接続するエージェントの選択、通知方法の選択を順に案内します。あとから「設定 → 情報 → ようこそガイド」で開き直せます。

継続して使う場合は、`build/AgentDock.app` を「アプリケーション」フォルダに移動し、AgentDock の設定で「ログイン時に起動」をオンにしてください。

> アプリはローカルの ad-hoc 署名です。ほかの人からビルド済みのアプリを受け取った場合、初回起動時に macOS にブロックされることがあります。上の「ダウンロード」の手順で許可してください。

## Windows 版

`windows/` フォルダは Windows x64 版（Electron）です。機能は Mac 版と同じで、トレイアイコンとトレイのパネル、フローティングウィンドウ、あなたが必要なときのポップアップ（タスクバーの隅に表示）、メインウィンドウ、初回ガイド、3 言語、通知音、AgentDock からの承認 / 拒否、進捗報告ツール、独自のエージェント（`agentdock://` リンク）に対応しています。

**ダウンロード**：GitHub の Releases（または Actions の最新「Windows build」の成果物）から：

- `AgentDock-<バージョン>-win-x64-setup.exe`：インストーラー。現在のユーザーにインストールし、管理者権限は不要です
- `AgentDock-<バージョン>-win-x64-portable.exe`：ポータブル版。そのまま実行できます

コード署名がないため、初回は SmartScreen が「Windows によって PC が保護されました」と表示することがあります。「詳細情報 → 実行」を選んでください。Windows 10 1803 以降が必要です（標準の `curl.exe` を使います）。

**自分でビルドする**（Node.js 20 以上。macOS / Linux からのクロスビルドも可能）：

```bash
cd windows
npm ci
npm test            # 自己テスト：一時フォルダで各エージェントを接続 / 解除し、イベントと承認を再現
npm run dist        # dist/ にインストーラーとポータブル版を作成
```

Mac 版との違い：

- メニューバーの代わりにタスクトレイを使います。左クリックでパネル、右クリックでメニュー。アイコンが「^」の中に隠れたら、タスクバーの設定で表示に固定してください
- hook の転送スクリプトは `%USERPROFILE%\.agentdock\agentdock-hook.cmd`（Windows 標準の `curl.exe` を使用）。進捗報告ツールは `AgentDock.exe` が直接実行します
- カードをクリックすると、そのセッションのターミナルのウィンドウを最前面に出します（Windows Terminal、VS Code、Cursor、WezTerm、Git Bash など）
- コマンドライン：`AgentDock.exe --status`、`--connect <agent>`、`--disconnect <agent>`、`--connect-mcp <agent>`、`--connect-custom "agentdock://connect?..."`

> Windows 版は Mac 版から移植したもので、自己テストと画面は macOS 上で確認済みですが、実際の Windows PC ではまだ十分に検証していません。問題があれば issue をお寄せください。

## 使い方

### 1. エージェントを接続する

メニューバーのアイコンをクリックし、パネル右上のメニューから「エージェント接続…」を選びます（メインウインドウの接続ページが開きます）：

1. この Mac にインストールされているエージェントが一覧に表示されます
2. 「接続」を押すと、どの設定ファイルに何を追加するかを先に確認できます
3. 確認すると、AgentDock は**元のファイルをバックアップ**（`<元のファイル>.agentdock-backup-<日時>`）してから、`agentdock` の印が付いた項目だけを追加します。既存の設定には触れません
4. 下の「進捗報告（MCP）」は別途接続します。入れるとエージェントが何ステップ目かを報告します

接続**後に新しく始めた**セッションだけが表示されます（すでに開いているセッションは設定を読み直しません）。Codex のデスクトップアプリは ⌘Q で終了してから開き直してください。

いつでも「解除」でき、AgentDock は自分が追加した項目だけを削除します。

### 2. 状態を見る

| 場所 | 内容 |
|---|---|
| メニューバーのアイコン | 動いているエージェントのロゴを重ねて表示。対応待ちのロゴは跳ねて件数を表示 |
| メニューバーのパネル | すべてのセッションを「対応待ち → 作業中 → 完了」の順に表示 |
| フローティングウインドウ | ドラッグ可能で常に最前面。プラットフォームごとに 1 行で、カーソルを合わせるとセッションを表示。縦バーにも縮められます |
| メインウインドウ | ホーム（対応待ちのカード・作業中・最近のアクティビティ）、すべてのセッション、エージェント接続、設定。サイドバーは細いカプセルにたためます |

<p align="center"><img src="docs/manual-main.png" width="800" alt="AgentDock のメインウインドウ：ホーム"></p>

**サイドバーをカプセルにたたむ**：メインウインドウ左上の「AgentDock」の横にある ‹ をクリックすると、サイドバーが左端の細いカプセルになり、ホームやセッションを広く使えます。カプセルにはホーム・すべてのセッション・エージェント接続・設定のボタンと、その下にエージェントごとの状態リングが残ります：

- 白いリング：作業中。進んだぶんだけリングが伸びます
- 細いシャンパン色のリングと角の点：対応待ち
- 薄い表示：完了

エージェントをクリックすると、いちばん急ぎのセッションを開きます。カプセル下の ›（または上のアイコン）で元に戻します。たたんだか広げたかは次回も覚えています。

<p align="center"><img src="docs/manual-sidebar-collapsed.png" width="800" alt="カプセルにたたんだサイドバー"></p>

**フローティングウインドウ**：エージェントごとに 1 行。右上の縦バーのボタンで、画面端に沿った状態リングの列に縮められます。カーソルを合わせると広がります。

<p align="center"><img src="docs/manual-floating.png" width="370" alt="フローティングウインドウと縦バー"></p>

進捗：多くのエージェントは実際の進捗を報告しないため、AgentDock はステップ数から推定し、カード下端の白い細いライン（先端に光る点）で表します（パーセントは表示しません）。進捗報告を入れると、エージェント自身が報告した「4 / 7」を表示します。

### 3. 承認 / 拒否

Claude Code、Codex、Qwen Code、WorkBuddy、ZCode が権限を求めると、AgentDock は実行しようとしているコマンドをカードで表示します：

- 「承認」または「拒否」を押すと、結果がそのままエージェントに返ります。ターミナルに切り替える必要はありません
- 「ターミナルで対応」を押すか、待ち時間（既定 30 秒、設定で変更可）内に操作しなければターミナルに戻り、エージェントがいつも通りターミナルで確認します
- AgentDock が起動していなくても、エージェントの動作には影響しません

ほかのエージェントも対応が必要なときはポップアップと通知音でお知らせしますが、対応はターミナルで行います。

### 4. 自作のエージェントを接続する

エージェントが Claude Code 形式の hook（JSON）か MCP に対応していれば、「エージェント接続 → カスタムエージェント → 追加」から登録できます。ユーザー向けに 1 行コマンドで接続することもできます：

```bash
open "agentdock://connect?name=My%20Agent&hooks=~/.myagent/settings.json&mcp=~/.myagent/mcp.json&rules=~/.myagent/AGENTS.md&app=com.example.myagent"
```

| パラメータ | 説明 |
|---|---|
| `name` | 必須。表示名 |
| `id` | 任意。既定では name から生成 |
| `hooks` | Claude Code 形式の hook 設定ファイル（JSON） |
| `mcp` | MCP 設定ファイル：`.json` なら `mcpServers.agentdock`、`.toml` なら `[mcp_servers.agentdock]` に書き込み |
| `rules` | グローバルルールファイル（Markdown）。「進捗を報告して」という一文を追加します |
| `app` | アイコンに使うアプリ：bundle id または `.app` のパス |

`hooks` と `mcp` の少なくとも一方が必要です。リンクを開くと、AgentDock は変更するファイルをダイアログで一覧表示し、確認するまで何も書き込みません。パスはホームフォルダ内に限られます。

hook の仕組みがないプログラムからも、イベントを直接送れます：

```bash
curl -X POST http://127.0.0.1:47321/event \
  -H 'X-AgentDock-Agent: myagent' -H 'Content-Type: application/json' \
  -d '{"hook_event_name":"UserPromptSubmit","session_id":"s1","cwd":"/path/to/project","prompt":"ログインを修正"}'
```

イベントの形式は Claude Code の hook と同じです（`SessionStart`、`UserPromptSubmit`、`PreToolUse`、`PostToolUse`、`Notification`、`Stop`、`SessionEnd`）。

### 5. 設定

| セクション | 項目 |
|---|---|
| 一般 | 言語（システムに合わせる / 中文 / English / 日本語、切り替えるとすぐ反映）、ログイン時に起動、起動時にメインウインドウを開く |
| フローティングウインドウ | 表示 / 非表示、起動時に表示、カーソルを合わせたときのセッション表示（横に表示 / その場で展開） |
| 通知とサウンド | 通知の方法（AgentDock のポップアップ / システム通知 / ポップアップしない）、完了時にも通知、承認の待ち時間（10 / 20 / 30 秒）、通知音（クリア / システム / オフ、試聴可） |
| プライバシーとデータ | 完了したセッションと最近のアクティビティを消去、`~/.agentdock` を Finder で表示 |
| 情報 | バージョン、GitHub、ようこそガイドを開き直す |

### 6. コマンドライン

```bash
APP=build/AgentDock.app/Contents/MacOS/AgentDock
$APP --status                          # 各エージェントのインストール・接続状況
$APP --connect claude                  # セッション状態を接続（hook）
$APP --disconnect claude
$APP --connect-mcp codex               # 進捗報告を接続（MCP）
$APP --disconnect-mcp codex
$APP --connect-custom "agentdock://connect?name=..."
$APP --disconnect-custom <id>
```

エージェント名：`claude` `codex` `gemini` `kimi` `deepseek` `antigravity` `cursor` `copilot` `qwen` `opencode` `workbuddy` `zcode`。

## アンインストール

1. 「エージェント接続」ですべてのエージェントを解除（または `--disconnect` / `--disconnect-mcp`）
2. AgentDock を終了してアプリを削除
3. `~/.agentdock/` を削除（hook スクリプト、MCP 起動スクリプト、カスタムエージェントの登録）
4. 設定も消す場合：`defaults delete local.agentdock`

接続時に作られた `.agentdock-backup-*` のバックアップは、必要に応じて削除してください。

## よくある質問

**メニューバーにアイコンが見当たらない。** ノッチ付きの Mac でメニューバーが混んでいると、macOS が一部のアイコンをノッチの裏に隠します。フローティングウインドウを使うか、⌘ を押しながらメニューバーのアイコンをドラッグして並べ替えてください。

**接続したのにセッションが表示されない。** 接続後に始めたセッションだけが表示されます。Codex のデスクトップアプリは完全に終了（⌘Q）してから開き直してください。Gemini CLI は信頼していないフォルダでは MCP ツールを無効にします（Gemini 側の仕様です）。

**エージェントが遅くならない？** hook スクリプトはバックグラウンドで送信し、最大 1 秒しか待ちません。AgentDock が起動していなければすぐに静かに失敗します。AgentDock の返答を待つのは権限リクエストだけです（最大 30 秒、過ぎるとターミナルに戻ります）。

## 仕組み

```
エージェントの hook ─► ~/.agentdock/agentdock-hook.sh <agent> ─► POST 127.0.0.1:47321/event
エージェントの MCP  ─► AgentDock --mcp <agent>（report_progress）─┘
                                                                 ▼
                    AgentDock：セッション状態 → メニューバー / フローティングウインドウ / ポップアップ / メインウインドウ
```

ソースの構成、各エージェントの接続の詳細、ハマりどころは [DEVNOTES.md](DEVNOTES.md)（中国語）にまとめています。

## コントリビュート

問題やアイデアがあれば [issue を作成](https://github.com/A1ice17/AgentDock/issues/new/choose)してください（短いテンプレートがあります）。PR も歓迎します。特に：

- Cursor、Copilot CLI、Qwen Code、OpenCode、Antigravity、WorkBuddy、ZCode の実際のセッションでの検証
- 対応エージェントの追加
- 英語・日本語訳の改善（`Sources/AgentDock/Translations.swift`。変更後に `python3 scripts/check-translations.py` を実行）

変更前に [DEVNOTES.md](DEVNOTES.md) を読んでください。エージェントを追加するときも同じ原則に従ってください：設定を変える前にバックアップし、`agentdock` の印が付いた項目だけを追加・削除する。

## ポスター

英語の A4 ポスター（表・裏）。両面印刷用：[PDF](docs/poster/AgentDock-poster-en.pdf) · [表](docs/poster/AgentDock-poster-en-front.png) · [裏](docs/poster/AgentDock-poster-en-back.png)

## ライセンス

[MIT](LICENSE)

画面に表示する各エージェントのアイコンは、お使いの Mac にインストールされているアプリから読み込んでいます。リポジトリには含まれていません。各商標はそれぞれの所有者に帰属します。
