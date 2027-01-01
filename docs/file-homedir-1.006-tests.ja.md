# File::HomeDir 1.006：環境依存テストの検証記録

[Issue #113](https://github.com/kawamurashingo/cpan-rescue/issues/113) のテスト限定修正案です。File::HomeDir 本体、CPAN配布、保守権限、外部Issueには変更を加えていません。実Androidでの原因は未確定です。

## 原本と修正案

- [File-HomeDir-1.006.tar.gz](https://cpan.metacpan.org/authors/id/R/RE/REHSACK/File-HomeDir-1.006.tar.gz) SHA-256 `593737c62df0f6dab5d4122e0b4476417945bb6262c33eedc009665ef1548852`
- [File-Which-1.27.tar.gz](https://cpan.metacpan.org/authors/id/P/PL/PLICEASE/File-Which-1.27.tar.gz) SHA-256 `3201f1a60e3f16484082e6045c896842261fc345de9fb2e620fd2a2c7af3a93a`
- [テスト限定パッチ](file-homedir-1.006-tests.patch) SHA-256 `9e25626719f5b1fdafb8e92807ee8d166640d82d67a15f7234b9cec6e488ed38`

上流の著作権および配布条件を保持します。原本のLICENSEはPerl本体と同様の条件（Artistic LicenseまたはGPL v1以降）を指定しています。

## 原因を分離した結果

`t/20_empty_home.t` はHOMEを空にしますが、Unix driverはLOGDIRも見ます。またUnix driverはpasswdのホームが存在しない場合undefを返します。これらを分離し、テストのみでLOGDIRを消去し、該当driverに限って期待値を修正します。

`t/02_main.t` のrootホーム検査は別の環境仮定です。非rootのUnix driver派生の場合だけ、passwdの実在ディレクトリを正確に期待し、なければundefを期待します。他のdriverおよびroot本人の既存assertを維持します。

## 再現手順

Debian 13 / Perl 5.40.1 の検証環境で、公開原本の取得後にはネットワーク分離し、合成HOME/LOGDIRを使いました。ユーザー名前空間・ネットワーク名前空間が利用できるLinuxが前提で、実Androidや本番サーバーでの実行は不要です。

1. 上記の原本2つを新しい作業ディレクトリに取得し、SHA-256を照合する。パッチも同じディレクトリにコピーしSHA-256を照合する。
2. 原本を展開してFile-HomeDir-1.006に移動する。パッチ適用前の実験は別の展開先で行う。
3. 次のコマンドで適用と再現を実施する。

```bash
# File-HomeDir-1.006/ から実行
patch --dry-run -p1 < ../file-homedir-1.006-tests.patch
patch -p1 < ../file-homedir-1.006-tests.patch

mkdir -p ../synthetic-home ../synthetic-logdir
base="$(cd .. && pwd)"
export PERL5LIB="$base/File-Which-1.27/lib:$PWD/lib"

for mode in preserve root; do
  if [ "$mode" = preserve ]; then
    flags=(-U --map-current-user -n)
  else
    flags=(-Urn)
  fi
  unshare "${flags[@]}" env -u LOGDIR HOME="$base/synthetic-home" prove -lr t
  unshare "${flags[@]}" env LOGDIR="$base/synthetic-logdir" HOME="$base/synthetic-home" prove -lr t
done
```

## 実測

2027-01-01 JST、正確な原本にdry-runおよびパッチ適用し、次の4条件を再現しました。

| Linux環境 | LOGDIR | 合格 |
|---|---|---:|
| UID維持 | 未設定 | 81/81 |
| UID維持 | 合成値 | 81/81 |
| UID0マッピング | 未設定 | 81/81 |
| UID0マッピング | 合成値 | 81/81 |

延べ324テスト合格、Darwin専用3テストファイルは環境非該当でスキップ。現行のプログラム動作・セキュリティ・Androidでの2件の失敗原因を保証する検証ではありません。上流Issueの照合と保守者の判断は別の段階です。

**English scope:** Reproducible test-only candidate for two Linux environment assumptions; no product-code changes, no Android verification, no upstream submission.
