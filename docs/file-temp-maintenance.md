# File::Temp 0.2312: maintenance support and temporary-file handling

[日本語](#日本語) · [Maintenance issue #107](https://github.com/kawamurashingo/cpan-rescue/issues/107)

## Scope

File::Temp is used by Perl applications, including CPAN Rescue's offline recovery tool. The [29 December 2026 review](https://github.com/kawamurashingo/cpan-rescue/issues/107) found an open advisory ([CPANSA snapshot](https://github.com/briandfoy/cpan-security-advisory/tree/f2add28bb91079ab9ada0e2ab52bf4e2cea0279a), CVE-2011-4116; affected range `>0`, no fixed version recorded). Upstream [issue #14](https://github.com/Perl-Toolchain-Gang/File-Temp/issues/14) was open at that time. This is maintenance support, not an ownership or co-maintainer request, a security fix, or a claim about all installations. Check fresh package-specific advice before deciding whether an environment is suitable.

## Ordinary-use guidance

The [File::Temp 0.2312 documentation](https://metacpan.org/release/ETHER/File-Temp-0.2312/view/lib/File/Temp.pm) describes the `tempfile` handle-based API, `DIR`, `UNLINK` and platform-dependent cleanup. When an application needs temporary files:

- Use a directory selected and controlled by the application/operator, with access limited to the intended users. Do not assume a default or shared directory is appropriate for your threat model.
- Use the handle returned by `tempfile` for ordinary reading and writing. Check processing and cleanup errors. Avoid reopening a temporary filename merely to read back data already accessible through the handle.
- Choose suitable permissions and an explicit cleanup policy. Automatic cleanup depends on the API, platform and how the process terminates; do not guarantee deletion after abnormal termination. If handling sensitive data, assess storage and retention separately.
- For existing code, review where temporary files are created, who can access that directory, and the application's operational requirements before adopting a change. These practices are not a verified mitigation for CVE-2011-4116; no fix has been established.

Our [offline recovery drill](preservation.md) creates a temporary file in the destination's parent directory to publish verified bytes. It assumes an operator-controlled private directory; the tool does not establish the safety of an arbitrary destination or validate its entire access-control context. Do not use a shared or untrusted output directory.

## Evidence and next step

On 30 December 2026 JST, the original File-Temp-0.2312 CPAN archive (SHA-256 `6fa961d955cf84d5b87f2f219a723cf77cb44b79282793f6819ccb19e8d0b884`, [release](https://metacpan.org/release/ETHER/File-Temp-0.2312)) was loaded from its extracted source with Debian 13 x86_64, Perl 5.40.1 and an isolated network namespace. The recovery tool's existing 12 tests passed using that exact version, including alternate valid copies, mismatches and simulated read errors. These are ordinary recovery checks, not vulnerability reproduction, a complete File::Temp test suite, or verification of security or other platforms.

Next: monitor official advisory and upstream release evidence. Review any upstream proposed documentation or fix before testing or adoption. Do not request ownership or publish a fix on behalf of upstream.

## 日本語

File::Temp は多くの Perl アプリケーションで利用され、CPAN Rescue のオフライン復元ツールでも使用しています。[2026年12月29日の調査](https://github.com/kawamurashingo/cpan-rescue/issues/107)では、[CPANSA の固定スナップショット](https://github.com/briandfoy/cpan-security-advisory/tree/f2add28bb91079ab9ada0e2ab52bf4e2cea0279a)で CVE-2011-4116 の対象範囲が `>0`、修正版の記載なしと確認しました。[上流 Issue #14](https://github.com/Perl-Toolchain-Gang/File-Temp/issues/14)も当時未解決です。これは保守支援であり、保守権限の譲渡依頼、修正済みの宣言、全環境の評価ではありません。

[File::Temp 0.2312 の文書](https://metacpan.org/release/ETHER/File-Temp-0.2312/view/lib/File/Temp.pm)に沿った通常利用上の確認事項：

- アプリケーションや運用者が管理し、意図した利用者にアクセスを限定したディレクトリを選びます。既定値や共有ディレクトリが利用環境に適切とは限りません。
- 通常の読み書きには `tempfile` が返すファイルハンドルを使用し、処理・後片付けの失敗を確認します。同じデータの読み戻しのためだけに名前で開き直す必要はありません。
- 適切な権限と明示的な後片付け方針を選びます。異常終了後まで自動削除を保証せず、機密データの保存・保持は別に評価します。
- 既存コードが一時ファイルを作成する場所、そのアクセス権、運用要件を確認してから変更します。これらは CVE-2011-4116 の検証済み緩和策ではありません。

[オフライン復元実験](preservation.md#日本語)では、出力先の親ディレクトリに一時ファイルを作り、照合した内容を公開します。運用者が管理する専用の非公開ディレクトリが前提であり、復元ツール自体が任意の出力先の安全性・アクセス制御全体を検証するわけではありません。

2026年12月30日 JST に、ハッシュ照合済みの File-Temp-0.2312 原本を展開して読み込み、Debian 13 x86_64 / Perl 5.40.1 / ネットワーク隔離環境で既存の復元テスト12項目が合格しました。正常な代替コピー、ハッシュ不一致、模擬読み取りエラーを含む復元検証です。脆弱性の再現・修正確認、File::Temp 全テスト、他のOSでの保証には当たりません。

今後は一次情報の更新を追い、上流の文書・修正候補をレビューしてから互換性を確認します。保守権限の変更・上流への投稿・CPAN公開を独断で行いません。
