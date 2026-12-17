# Rayvy

**⌥Space** で開く Mac 用ランチャーです。アプリの起動、システム設定の検索、画面のロックを同じ入力欄から操作できます。

<img src="docs/preview.png" width="608" alt="Rayvyで「設定」を検索し、Wi-FiやBluetoothなどの設定ページを選ぶ画面">

## はじめに

Apple Silicon 搭載の Mac（macOS 13 以降）で使えます。[最新版の ZIP と SHA-256](https://github.com/Mkamono/rayvy/releases/latest) をダウンロードし、チェックサムを照合してから ZIP を展開します。`Rayvy.app` を「アプリケーション」に移して開きます。

配布版は Apple の公証を受けていません。起動が制限された場合は、[Apple の案内](https://support.apple.com/ja-jp/guide/mac-help/mh40617/mac)を確認してください。

ウインドウ操作や履歴からの貼り付けを使う場合は、「システム設定」→「プライバシーとセキュリティ」→「アクセシビリティ」で Rayvy を許可します。

## ⌥Space で試す

入力すると候補が絞られます。↑↓ で選び、Return で実行、Esc で閉じます。よく選ぶ項目は次から上位に表示されます。

| 入力するもの | できること |
| --- | --- |
| アプリ名 | アプリを起動する、または手前に表示する |
| `Wi-Fi` | システム設定の Wi-Fi を開く |
| `Lock Screen` | Mac をロックする |
| `Keep Awake` | 自動スリープを防ぐ。解除はメニューバーのカップをクリック |
| コピーした URL | 既定のブラウザで開く |

よく使うアプリやコマンドは、選択した状態で **⌘K → Assign Hotkey…** からキーを割り当てると、次回から直接呼び出せます。`Manage Hotkeys` で一覧を確認できます。

## クリップボードと履歴

**⌘⇧V** でコピーしたテキストを検索し、Return で元の入力欄に貼り付けます。入力先を確認できないときはコピーだけ行います。

クリップボード履歴と、検索順位に使う選択時の検索語・利用記録は `~/Library/Application Support/Rayvy/` に保存されます。履歴を残したくない場合は `Open Rayvy Settings` で `[clipboard]` の `enabled` を `false` にします。特定のアプリだけを除外するには `excluded_bundle_ids` を使います。

## 自分のコマンドを追加する

`Open Rayvy Settings` で開く `~/.config/rayvy/config.toml` に次を追加すると、例えば `g Swift 配列` で既定のブラウザから Google 検索できます。検索語は Google に送られます。実行内容を確認できるコマンドだけを登録してください。

```toml
[[commands]]
name = "Google Search"
alias = "g"
command = "/usr/bin/open"
args = ["https://www.google.com/search?q={urlQuery}"]
```

---

[開発・リリース手順](docs/development.md) · [mise の設定例](mise.example.toml)
