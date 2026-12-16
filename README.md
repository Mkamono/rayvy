# Rayvy

<img src="Resources/AppIcon-1024.png" width="128" alt="Rayvy icon" />

macOS向けの軽量ランチャー。`⌥Space` → Command Palette → アプリ / Clipboard History / システム操作。

<img src="docs/preview.png" width="608" alt="Rayvyで「設定」を検索し、Wi-FiやBluetoothなどの設定ページを選ぶ画面">

## 概要

Rayvyは常駐型(Dockなし・メニューバーはKeep Awake中のみ)の小さなmacOSアプリで、次の1本のフローだけを軸にしている。

```text
Global Hotkey → Command Palette → Apps / Clipboard History / System Commands
```

意図的に小さく保っている — 高度なfuzzy searchも、GUI設定画面も、プラグインも、Cloud Syncもない。
詳しい設計と明示的なスコープ外一覧は [`SPEC.md`](SPEC.md) を参照。

パレットは608 × 482ポイントの固定サイズ。検索欄が空のときはアプリ・コマンド・設定を利用順で合計15件、別枠で履歴5件まで表示する。
文字を入力すると、表示枠の外も含めて検索する。履歴専用画面では保存した全件が表示対象になる。
アプリの起動・終了や履歴の更新は、次の入力またはパレットを開き直したときに反映する。

## インストール

[mise](https://mise.jdx.dev) 経由:

```bash
cp mise.example.toml mise.toml   # または [bootstrap.packages] の項目だけ自分のmise.tomlにマージ
mise bootstrap
```

または [Releases](https://github.com/Mkamono/rayvy/releases) から `Rayvy-<version>-arm64.zip` をダウンロードし、
解凍して `Rayvy.app` を `/Applications` に移動する。

Rayvy.appはad-hoc署名(notarizeなし)のため、初回起動時にGatekeeperにブロックされる。
[トラブルシューティング](#トラブルシューティング)を参照。

Rayvy自身にはログイン時自動起動の仕組みは無い。必要なら `mise.example.toml` の
`[bootstrap.macos.launchd.agents.rayvy]` を有効にすると、mise側でLaunchAgentとして登録できる。

Rayvy が読み書きする設定は `~/.config/rayvy/config.toml` の1ファイルです。個人用と仕事用を分ける場合は、mise 側でこのファイルをプロファイル別に追跡します。

```toml
[dotfiles."~/.config/rayvy/config.toml"]
mode = "track"
variants = [{ profile = "private" }, { profile = "work" }]
```

旧版で設定を分割していた場合は、更新前に `auto-quit.toml` と `commands.toml` の設定を `config.toml` に移し、`local_auto_quit` と `local_commands` を削除してください。

## ローカルビルド

Xcode Command Line Tools を導入し、`./scripts/build-app.sh` を実行すると、ad-hoc 署名済みの `dist/Rayvy.app` が生成されます。固定の証明書を使う場合は、起動前にマシン側で署名してください。

## 使い方

ランチャーのホットキー(デフォルト `⌥Space`)でCommand Paletteを開く。アプリ・System Commands・Clipboard
Historyをまとめて検索できる(fuzzyではない単純な文字列一致)。矢印キーとReturnで選択、Escapeで閉じる。

Chrome・Brave・Vivaldi などからインストールした Web アプリ（PWA）は、`~/Applications` 直下の
`* Apps.localized` または `* Apps` フォルダ内も自動検出します。アプリ名とブラウザが登録した名前で検索でき、
Return で起動、⌘K でショートカットや自動終了を設定できます。ブラウザ内のブックマークは対象外です。

⌘Kのヒントが出ている項目(アプリ、コマンド、Clipboard Historyの各項目)は `⌘K` でアクションメニューを開ける(Quit、
Reveal in Finder、Copy Bundle ID、Assign Hotkey…など)。
⌘K の後に文字を入力するとアクション名を大文字・小文字を区別せず部分一致で絞り込めます。↑↓で選んで Return で実行、Esc または ⌘K で元の検索語と選択位置に戻ります。

パレットが開いている間は、日本語IME等が検索の邪魔をしないよう自動的にRoman/アルファベット入力に切り替わり、
閉じると元の入力ソースに戻る。

### 通知を操作する

⌥Space で「通知」と検索します。操作にはアクセシビリティ権限が必要です。

| コマンド | 操作 |
| --- | --- |
| Dismiss Notification | 右上に表示されている先頭の通知を閉じる。検索欄で `通知 2` と入力すると、実行時点で上から2件目を閉じる |
| Dismiss All Banners | 右上に表示中の通知だけをまとめて閉じる |
| Clear All Notifications… | 確認後、通知センターの履歴も含めてすべて消去する |
| Open Notification Center | 通知センターを開く |

macOS 27 の日本語・英語の通知センターを対象としています。対象や操作ボタンが見つからない場合はビープ音で知らせます。
通知本文の取得や保存は行いません。通知の開閉にはメニューバーの時計を使用します。

### アプリごとの自動終了

⌥Space → アプリを選択 → ⌘K → Auto Quit… を開き、矢印キーで時間を選んで Return で確定します。
初期値は Off。30秒、1分、3分、5分、10分、30分から選べます。時間を直接入力する場合は `90s`、`3m`、`1h` のように入力します。
数字だけなら秒単位で、1秒以上の整数を指定します。現在値にはチェックが付きます。

- `Manage Auto Quit` または「自動終了」で設定済みアプリを検索し、Return で変更、Off で解除します。Esc で戻ります。
- 別のアプリに切り替えると計測を開始し、戻ると取り消します。Rayvyを開くだけでは計測を開始しません。スリープ復帰時は待機中の時間を計り直します。
- Rayvy起動時や時間変更時にすでに背面にある対象はその時点から計ります。通常終了を一度だけ要求し、強制終了はしません。Finder、Rayvy、常駐専用アプリは対象外です。
- 「Skip during playback」をオンにすると、期限時に音声出力または画面スリープの抑止を検出したアプリの終了を延期します。設定時間（最短30秒）後に再確認します。初期値はオフです。時間が Off のときは、保護を選んでから時間を確定してください。
- 再生判定は目安です。無音動画や別プロセスでの再生を見逃したり、再生以外の画面点灯維持や別のWebKitアプリを再生中とみなしたりする場合があります。プロセスごとの音声情報が使えない場合、既定の出力機器が使用中なら延期します。書き出しなどの作業は保護されません。

`~/.config/rayvy/config.toml` の `[auto_quit]` に `"com.example.App" = 180` のように秒数を、
`[auto_quit_playback]` に同じアプリIDで `true` または `false` を保存します。

### 検索結果の表示順

アプリ・コマンド・システム設定をまとめ、名前の完全一致、同じ検索語での選択スコア、名前の前方一致、全体の利用スコアの順に優先します。検索中は一致したアプリ、コマンド、履歴を件数で打ち切りません。通常のコマンドや設定ページを選ぶと、検索語とコマンドIDをアプリと同じファイルに集計します。
検索欄が空なら全体の利用スコアを使います。再起動・システム終了・全アプリ終了は検索語を入力してから候補に表示します。直接割り当てたキーの動作は変わりません。URLや輝度などの直接入力は先頭に表示し、ほかの一致候補も残します。検索語の英字の大小は区別しません。

Rayvyからアプリを開くと1点加算し、30日ごとに重みが半分になります。Direct Hotkeyでの起動・前面化は全体だけに加算し、非表示は数えません。
アプリを開いた検索語、アプリID、集計スコアと更新日時を `~/Library/Application Support/Rayvy/app-usage.json` にローカル保存します。
検索しただけの語、履歴の貼り付け、Rayvy以外からの起動は記録しません。リセットするにはRayvyを終了してからこのファイルを削除します。

## 設定

設定は単一のTOMLファイルにまとまっており、初回起動時にデフォルト値で作成される。

```text
~/.config/rayvy/config.toml
```

保存すると再起動なしでHot Reloadされる。例:

```toml
[launcher]
hotkey = "option+space"

[clipboard]
enabled = true
max_items = 100
excluded_bundle_ids = []
hotkey = "cmd+shift+v"

[[hotkeys]]
key = "option+t"
bundle_id = "com.mitchellh.ghostty"
```

Hotkeyの文字列は修飾キー(`cmd`/`command`、`option`/`opt`/`alt`、`shift`、`control`/`ctrl`)とキーを `+` で
つなげる(例: `"cmd+shift+t"`)。不正な値にすると、以前の割り当てをそのまま残さず解除する。

通常の検索欄に ⌘V で HTTP/HTTPS の URL を貼り付け、Return を押すと既定のブラウザで開きます。検索欄では ⌘A・⌘C・⌘X も使えます。

## カスタムコマンド

`~/.config/rayvy/config.toml` に `[[commands]]` を追加します。変更は保存時に反映されます。

次の例では `g Swift 配列` と入力して Return を押すと、既定のブラウザで Google 検索を開きます。

```toml
[[commands]]
name = "Google Search"
alias = "g"
command = "/usr/bin/open"
args = ["https://www.google.com/search?q={urlQuery}"]
description = "既定のブラウザで検索"

[[commands]]
name = "Downloads"
command = "/usr/bin/open"
args = ["Downloads"]
```

- `alias` を付けると「短縮名 + 空白 + 本文」で実行します。名前から選んだ場合は本文の入力に進みます。空の本文では実行しません。短縮名なしなら Return ですぐ実行します。
- `command` には実行ファイルの絶対パス、`~/` からのパス、または PATH 上の名前を指定します。ホームディレクトリで起動し、本文は標準入力に UTF-8 で渡します。シェルによる展開は行いません。`args` 内の `{urlQuery}` は URL エンコードした本文に置き換えます。
- 実行ファイルや `requires` に指定したアプリのパス・コマンドが見つからない項目は設定読込時に除外します。自分で信頼できるコマンドだけを登録してください。
- 実行中はメニューバーに名前を表示します。終了コードが 0 のときだけ利用回数を加算し、本文は Rayvy の順位付け用ファイルに保存しません。出力の表示は実行先で行ってください。

## 外部モニターの明るさ

Apple Silicon MacにDDC/CI対応の外部モニターを1台接続して使用します。
パレットに `br`、`brightness`、`明るさ` のいずれかを入力すると現在値を表示します。
左右キーで5%ずつ変更できます。`br 80` のように0〜100の数値を指定してReturnで適用します。

パレットを開かずに Control + Option + Command + ↑ / ↓ でも5%ずつ調整できます。
以下の設定でキーを変更できます。空文字で無効になります。

```toml
[brightness_shortcuts]
up = "control+option+cmd+up"
down = "control+option+cmd+down"
```

モニターのDDC/CI設定とケーブルやドックの対応を確認してください。
macOSの非公開IOKit APIを利用するため、OSの変更により動作しなくなる可能性があります。

## ウインドウ操作

現在のディスプレイの表示領域に合わせて、手前のウインドウを配置します。パレットでも
「Fill Screen」「Tile Window Left」「Tile Window Right」「Tile Window Bottom」を実行できます。

| 操作 | 既定のキー |
| --- | --- |
| 画面全体に表示 | Option + ↑ |
| 左半分に配置 | Option + ← |
| 右半分に配置 | Option + → |
| 下半分に配置 | Option + ↓ |

設定を変える場合は [window_shortcuts] テーブルの fill、left、right、bottom に
ショートカットを書きます。空文字にすると、そのショートカットだけが無効になります。
ウインドウ操作にはRayvyのアクセシビリティ許可が必要です。

## Direct Hotkeys

`[[hotkeys]]` の各エントリは、パレットを開かずにbundle ID指定でアプリへ直接グローバルショートカットを割り当
てます。未起動なら修飾キー（⌘・⌥・⌃・⇧）をすべて離した時点で起動します。
すべてのウィンドウが最小化されている場合は、アプリが最前面でもウィンドウを1つだけ復元します（アクセシビリティ権限が必要です）。
表示中のウィンドウがあれば、バックグラウンドのアプリは前面に出し、最前面のアプリは隠します。

アプリやコマンドを検索して選び、`⌘K` → **Assign Hotkey…** → 使いたいキーの組み合わせを押します。設定済みなら **Change Hotkey…** で変更、**Remove Hotkey** で解除できます。Rayvy 内で使用中のキーは現在の割り当て先が表示されます。Return で移動、Esc でキャンセルします。ランチャーのキーを解除した場合は Finder から Rayvy を開いて再設定できます。

登録中は押しているキーを表示し、文字や記号などのキーを離すと確定します。Esc 単独でキャンセルできます。英数字、記号（`option+[` など）、矢印、Home・End・Page Up・Page Down、F1〜F20、Esc などに修飾キーを組み合わせられます。テンキーなど名前のないキーは仮想キーコード（例 `option+keycode76`）で保存します。キー変換ツールを使っている場合は、Rayvy に届いた変換後の組み合わせを登録します。

- Lock Screen や Restart などはキーを押すとそのまま実行します。再起動やシステム終了には誤って押しにくい組み合わせを選んでください。
- 入力が必要なカスタムコマンドは、`g ` などのエイリアスを入力済みの状態でパレットを開きます。続けて検索語や指示を書き、Return で実行します。
- ウィンドウ操作は各コマンド、輝度の上下は Brightness の `⌘K` から変更できます。

**Manage Hotkeys** ではランチャーとクリップボード履歴も変更できます。履歴から戻ると、ホットキーの管理や自動終了の編集中も元の画面と入力が復元されます。通常検索と履歴は各ショートカットで切り替え、同じキーでもう一度閉じます。

アプリ名、コマンド名、bundle ID、キーで割り当てを検索し、Return または ⌘K で変更・解除できます。Esc で元の検索に戻ります。

手動で編集する場合、アプリは `[[hotkeys]]` に bundle ID（アプリの ⌘K → Copy Bundle ID）とキーを指定します。コマンドは次のように指定します。

```toml
[command_shortcuts]
"system.lockScreen" = "control+option+l"
"custom.g" = "control+option+g"
```

## Clipboard History

Rayvyはシステムのペーストボードを監視し、重複排除済みの履歴をメモリ上に保持する(テキストのみ、
`~/Library/Application Support/Rayvy/clipboard.json` に永続化)。専用ホットキー(デフォルト
`cmd+shift+v`)でClipboard History専用のパレット表示に直接ジャンプでき、項目を選ぶと再コピーした上で
直前までフォアグラウンドだったアプリへペーストする。

`[clipboard]` で設定可能: `enabled`、`max_items`、`excluded_bundle_ids`(これらのアプリがフォアグラウンド
の間のコピーは無視する — パスワードマネージャーなど)、`hotkey`。

ペーストにはAccessibility権限が必要([トラブルシューティング](#トラブルシューティング)参照)。権限が無く
ても項目自体はペーストボードに残るので、手動での `⌘V` は可能。

HTTP/HTTPS の URL だけを含む履歴は ⌘K → **Open URL** で既定のブラウザに開けます。Return は通常どおりペーストします。

## System Commands

パレットから: Lock Screen（画面ロック）、Manage Hotkeys、Sleep、Restart、Shut Down、Quit All Applications、
Quit `<起動中のアプリ>`(起動中アプリごと)、Open Rayvy Settings(`config.toml`を開く)、
Rayvy Docs(このREADMEをGitHubで開く)、Quit Rayvy。

**Keep Awake**（`caffeinate`、`スリープ防止` でも検索可）で、Macと画面の自動スリープを防止します。
同じ検索で **Stop Keeping Awake** を選ぶか、Rayvyを終了すると解除されます。
有効な間だけメニューバーにコーヒーカップが表示されます。カップを左クリックすると解除できます。
内部では `caffeinate -dims` を使います（`-s` はAC電源接続時のみ有効）。

## トラブルシューティング

**初回起動時にGatekeeperにブロックされる**(「"Rayvy.app"は壊れているため開けません」など) —
Rayvy.appはad-hoc署名でnotarizeされていないため。Finderでアプリを右クリックして「開く」を選ぶか、
quarantine属性を外す:

```bash
xattr -d com.apple.quarantine /Applications/Rayvy.app
```

**Accessibility権限を許可したのにClipboard Historyがペーストできない** — 権限チェックはRayvyの起動時にしか
再評価されない。System Settings → プライバシーとセキュリティ → アクセシビリティで許可した後、Rayvyを
再起動する。

**`config.toml`を編集したらHotkeyが効かなくなった** — Hotkeyの文字列にtypoがないか確認する。認識できない
修飾キーやキーを指定すると、以前の値を残さずその場でバインドが解除される(上記「設定」参照)。

## システム設定とショートカット表示

パレットに `設定` または `settings` と入力すると、よく使うmacOSの設定ページを一覧表示します。
`wifi`、`マイク`、`display`、`ログイン項目`、`権限` などでも検索できます。Returnで該当ページを開きます。

アプリ、ウインドウ配置、外部モニターの輝度調整は、割り当てたキーを検索結果の右端に表示します。
クリップボード履歴を開くキーは履歴の見出しに表示します。

## リリース

Apple Silicon の Mac で GitHub CLI にログインし、main に変更を push して CI を確認します。公開には `mise.example.toml` より新しいバージョンを指定します。

```sh
scripts/release.sh --dry-run
scripts/release.sh --publish X.Y.Z  # 実際のバージョンに置き換える
```

コミット済みの HEAD を一時ディレクトリでテスト、ビルドし、ZIP を展開して署名、arm64、バージョンを検証します。未追跡ファイルは含みません。公開時はリモートの main と一致し、追跡ファイルに変更がない状態で実行します。スクリプトがタグと GitHub Release を作成し、再取得した ZIP の SHA-256 を照合して `mise.example.toml` を main に反映します。

Xcode 本体がある場合は `swift test` を実行します。Command Line Tools のみの場合は、同じコミットの main の CI で XCTest が成功していることを公開前に確認します。

Mac が使えない場合は、最新の main から次の手順で GitHub ホストのランナーを使います。タグの push だけでは公開されません。

```sh
tag=vX.Y.Z
git push origin "HEAD:refs/tags/$tag"
gh workflow run release.yml --ref "$tag"
```

同じ版を両方から公開しないでください。失敗した場合はタグ、Release、配布ファイル、`mise.example.toml` の順に確認し、完了した処理を繰り返さずに残りを復旧します。

履歴の貼り付け時に元のアプリと入力先を確認できない場合は、コピーのみ行います。除外対象との切り替え時に検出したコピーは履歴に加えません。Quit は通常終了のみ要求します。
