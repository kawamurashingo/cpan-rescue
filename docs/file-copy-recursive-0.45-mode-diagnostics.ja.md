# File::Copy::Recursive 0.45: Cygwin権限試験の診断追加案

関連: [Rescue #110](https://github.com/kawamurashingo/cpan-rescue/issues/110)、
[上流 #53](https://github.com/drmuey/p5-File-Copy-Recursive/issues/53)。
DragonFlyの準備処理失敗は別件 [#37](https://github.com/drmuey/p5-File-Copy-Recursive/issues/37)。

## 目的

Cygwin 3.6.4-1 / Perl 5.45.3–5.45.6 の37報告では、指定0751と実際の
権限が異なるという失敗が確認されたが、実際のmode値はログに記録されていない。
同じ試験ディレクトリでnative mkdirの対照結果とpathmk/dircopyの実際のmode値、
OS、Perl、umask、指定modeを出力する。既存の7件の権限比較と、既存ディレクトリを
変更しないテストを全て維持する。製品コードや保護条件は変更しない。
診断に絶対パスを出力しない。上流#53のマージや修正済みを意味しない。

## 再現

原本: https://cpan.metacpan.org/authors/id/D/DM/DMUEY/File-Copy-Recursive-0.45.tar.gz
SHA-256: `d3971cf78a8345e38042b208bb7b39cb695080386af629f4a04ffd6549df1157`

パッチ: `file-copy-recursive-0.45-mode-diagnostics.patch`
SHA-256: `c2211a9c03d2c871aae90cc110161091075975c3da04f5617cc93e0856d9cf5d`

原本とパッチ適用コピーをそれぞれ使い捨て作業ディレクトリに配置する。
パッチを適用する前に `patch --dry-run -p1 < /path/to/patch` を確認し、
別コピーに適用後、配布版のテストを同一条件で実行する。
`prove -lr t` は `PERL5LIB` に下記の隔離libと対象配布 libを明示した。
ネットワークは `unshare -Urn` で隔離した。

|依存配布版|取得原本 SHA-256|
|---|---|
|Test-Deep 1.205|42781e9943a7a215e662c4973b9feafdc019fd16469bdb849a8537ee58956273|
|Test-File 1.995|8f1cc36b871493dfdac29bda459763711b5fd828895c0f326b6c8654babd5f09|
|Test-Warnings 0.038|3da27e003a3c3cafed3c09b42be05cf9bdbff0bee5c8590a731b02853880a273|
|Test-Fatal 0.019|d8f6b6c87bb399a7d60c295a94a4b741a85b23889cfd6b72f1ff62f0c55cf70b|
|Path-Tiny 0.152|7a4f44d4ba238fea57064558a8615317f02795733bcd082a894d47d2ece0a080|
|Try-Tiny 0.32|ef2d6cab0bad18e3ab1c4e6125cc5f695c7e459899f512451c8fa3ef83fa7fc0|

出典は各配布版の [MetaCPAN release API](https://fastapi.metacpan.org/v1/release/) 
の download_url と checksum_sha256。2027-01-02 JSTに照合した。

## 実測

Debian 13 / Perl 5.40.1、原本158/158、診断追加コピー158/158。
Windows固有のテストファイルは双方skip。umask0022、要求0751に対し、
native mkdir 0751、pathmk既存0755、新規2つ0751、dircopyの対象5つ0751。
パッチ適用後t/01.legacy.t SHA-256
`6c227ee4e3faa6738ce56dffe633bf63d893622c8ccb25ce40f922f07c01199a`。

既存の実Cygwin 3.6.12 / Perl 5.44.0の18件合格は別実験。
今回の追加診断はLinuxでのみ検証され、歴史的なCygwin環境の原因や権限値、
上流の採否は未確認。次に実Cygwinで同じ対照診断を実行するか、
上流から詳細ログ提供を得る必要がある。
