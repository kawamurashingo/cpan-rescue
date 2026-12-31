# Can we recover one CPAN release offline?

[日本語](#日本語)

Pick a release you maintain or have permission to retain. Can another maintainer recover the exact archive after the primary source disappears? A single package is enough to join this pilot.

1. Record the CPAN authors/id path, version, size, source, date and a trusted SHA-256 in a separate, access-controlled inventory. Check provenance before accepting a release. A digest computed from an unknown mirror alone cannot establish authenticity.
2. Keep the original archive under its versioned path in two independently managed locations. Keep one offline or versioned so upstream deletions cannot erase both. Consult [CPAN mirrors](https://www.cpan.org/SITES.html) and [BackPAN](https://backpan.perl.org/) for existing sources. Check licenses and removal requests before sharing. Keep copies private by default.
3. Disconnect the primary source. From the repository root on a Unix filesystem supporting hard links, run the drill below with local files. Perl needs Digest::SHA, File::Spec and File::Temp. Use a private, writable output directory and a new filename.
4. Repeat quarterly and after a maintainer change. Report the public distribution/version, date, available independent copies, outcome and recovery time in a CPAN Rescue issue. Omit private paths and credentials. Report failures too. Never upload archives to the issue.

## Offline drill / オフライン復元

```sh
prove t/restore-cpan.t
# Set SHA256 from your trusted inventory and A and B to local archive paths.
perl tools/restore-cpan.pl "${SHA256:?}" recovered.tar.gz "${A:?}" "${B:?}"
```

Missing files, source read errors and mismatches are skipped. Output write failures stop the drill. The tool publishes only matching bytes, refuses overwrites and exits nonzero on failure. It never extracts or runs packages. Installation, dependencies and compatibility need separate tests. The destination parent must be an operator-controlled private directory; this tool does not validate the entire access-control context. See [File::Temp maintenance and limitations](file-temp-maintenance.md) before using it.

## 日本語

自分が保守する、または保存の許可を得た配布物を1件選びます。配布元が消えても、次の保守者が同じファイルを取り出せるか試します。

1. CPANの authors/id 以下のパス、版、サイズ、取得元、日付、信頼できるSHA-256を、保存先とは別のアクセス管理された台帳に記録します。出所不明のコピーから計算した値だけでは真正性は確認できません。
2. 版ごとの原本を管理者や障害の影響範囲が異なる2か所に保存します。片方はオフラインまたは世代管理付きにし、同期元の削除が両方に波及するのを防ぎます。[CPAN](https://www.cpan.org/SITES.html)や[BackPAN](https://backpan.perl.org/)も活用します。原則非公開で保管し、再配布前にライセンスと削除要請を確認します。
3. 配布元への接続を切ります。台帳の値を SHA256、保存ファイルのパスを A と B に設定し、上のコマンドをリポジトリ直下で実行します。ハードリンク対応のUnix環境と、Perlの Digest::SHA、File::Spec、File::Temp を使います。出力先は自分だけが書き込める場所で未使用の名前を指定します。
4. 四半期ごとと保守者の交代時に再試験します。公開できる配布名と版、日付、独立した保存先の数、成否、所要時間をCPAN RescueのIssueに記録してください。失敗例も歓迎します。非公開パス、認証情報、配布物本体は掲載しません。

欠落、保存元の読み取りエラー、不一致は飛ばし、一致したコピーだけを復元します。出力先への書き込みエラーでは中止します。既存ファイルの上書きは拒否し、失敗時は非ゼロで終了します。展開や実行は行いません。依存関係の確保、インストール、動作確認は別途必要です。出力先の親ディレクトリは運用者が管理する非公開の場所に限定してください。このツールはアクセス制御全体を検証しません。[File::Temp の保守状況と注意事項](file-temp-maintenance.md#日本語)も参照してください。
