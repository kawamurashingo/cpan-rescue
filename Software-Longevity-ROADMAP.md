# Software Longevity — Acceleration Roadmap 2027–2029

**ソフトウェアを消費する文化から、世代を超えて使い、直し、受け継ぐ文化へ。**

[思想・7原則](Software-Longevity.md) · [統合進捗 Issue #106](https://github.com/kawamurashingo/cpan-rescue/issues/106) · [アクセスKPI #100](https://github.com/kawamurashingo/cpan-rescue/issues/100)

合意：2026-12-29 JST。2027年1月〜2029年12月を実証・体系化・波及の3年間とする。社会全体の文化転換は長期的な願いであり、3年で保証するものではない。AIを活用して、人間がAI・外部サービスに過度に依存せず長期的に選定・実行・保守できる根拠を残す。

## 三つの段階 / Three stages

| 年 / Year | 重点 / Focus | 到達条件 / Evidence of delivery |
| --- | --- | --- |
| 2027 | 実証 / Prove | CPAN全体の自動分析（母集団・取得状態を明示）、重点3,000件の個別調査、版別検証、実際の保守・継承事例、月間Discovery 10,000延べ訪問・15,000 PVの目標 |
| 2028 | 体系化 / Systematize | 日英の公開評価方法、機械可読スキーマ・オフラインデータ、外部レビューと再現報告、貢献・引継ぎ手順 |
| 2029 | 波及 / Extend | Perl以外の2エコシステムで限定実証を目指す、独立した利用事例と反例、方法の改訂、第三者が継続できる手順、3年間の成果レビュー |

## 四半期別の実行順序 / Quarterly plan

| 期間 | ゲート（計画目標、成果ではない） |
| --- | --- |
| 2027 Q1 | 基準の実測、出典・版・対象環境の定義。Discovery重点1,000件を中間目標、自動索引の母集団定義と差分収集、比較用の依存分析。自作ツールの互換性／依存の検証計画。 |
| 2027 Q2 | 重点3,000件を目標、既存7指標を維持。版別依存グラフ・CPANSA・テストと保守状況の収集。JQ::Lite/HTTP::API::Coreの実測・再現手順を公開。 |
| 2027 Q3 | 自動分析10,000配布物を中間目標に、検索性能、未確認データ、移行・保守判断、公開の保守／テスト事例を検証。 |
| 2027 Q4 | 定義した全対象CPAN配布物について分析状態を追跡できる基盤を目指す。独立した採用、保守・貢献成果をレビューし月間目標を評価。 |
| 2028 Q1–Q2 | 7原則を測定可能な指標と限界に翻訳。評価方法v1（日英）とデータ仕様、サンプル、反例、オフラインでの検証手順を公開。 |
| 2028 Q3–Q4 | 独立したレビュー・再現報告、共同保守・引継ぎ実験（同意のある参加のみ）、成果に基づく方法の修正。 |
| 2029 Q1–Q2 | データ取得・ライセンス・協力状況を確認し、Ruby/Python等の2エコシステムを候補に限定的な比較データと再現手順を検討・実証。 |
| 2029 Q3–Q4 | 比較実証・外部フィードバックを反映し、成果・失敗・限界・再現手順を公開。人が変わっても維持できる運用と2030年以降の計画を評価。 |

順序・日程は検証結果と利用可能な作業時間に応じて見直す。過去の目標は履歴として残し、未達成を達成済みとしない。古いシステムの運用継続を無条件に勧めない。

## 活動の統合 / Workstreams

| 活動 | 役割・既存課題 |
| --- | --- |
| [CPAN Discovery](https://github.com/kawamurashingo/cpan-discovery) | 発見、版別の比較・分析、公開APIと証拠。 [#3](https://github.com/kawamurashingo/cpan-discovery/issues/3)、[#30](https://github.com/kawamurashingo/cpan-discovery/issues/30)、[#33](https://github.com/kawamurashingo/cpan-discovery/issues/33)、[#36](https://github.com/kawamurashingo/cpan-discovery/issues/36)、[#39](https://github.com/kawamurashingo/cpan-discovery/issues/39) |
| CPAN Rescue（旧Open Steward） | 保守・継承、人間が責任を持つ。既存の保守・参加手順と候補選定、CVE監視を継続。 |
| [JQ::Lite](https://github.com/kawamurashingo/JQ-Lite) / [HTTP::API::Core](https://github.com/kawamurashingo/HTTP-API-Core) | 世代の異なる環境での実行、低依存・互換性の価値と限界の検証。宣言要件と実測結果を分ける。各リポジトリの既存リリース承認に従う。 |
| CPAN Testers | 正確な版・OS・Perl・結果の再現可能な観測を蓄積。秘密を含まないレビュー済み情報のみを公開し、個別の投稿承認ルールを保持。 |
| Software Longevity | 7原則、評価方法、貢献・継承資料の統一。独立した実績に基づく社会への還元。 |

## ロングセラー研究 / Long-lived software

2027-01-02 JST 追加。長く使われるソフトウェアの特徴を調べ、設計・修復・引継ぎに活かす。[Discovery #68](https://github.com/kawamurashingo/cpan-discovery/issues/68) で比較方法を管理する。全CPANの自動分析と重点3,000件の公開目標を維持する。

初出と最近の独立した利用根拠を別々に記録し、途中の空白を連続利用とみなさない。初公開から調査日までの満年数で次の6区分を用いる。初出が不確かな場合は下限または不明を示す。年数だけで推薦、安全性、保守停止を判断しない。

| 区分 | 満年数 | 研究の焦点 |
|---|---|---|
| Emerging | 5年未満 | 将来性 |
| Established | 5〜9年 | 定着の理由 |
| Long Seller | 10〜19年 | 継続利用の理由 |
| Veteran | 20〜29年 | 互換性と保守体制 |
| Legend | 30〜49年 | 世代を超えて使われた理由 |
| Heritage | 50年以上 | 技術の継承と進化 |

詳細調査10件の選定目安は20年以上の現役4件、10〜19年の現役3件、保守・継承課題2件、将来候補1件。各配布物の主目的は一つとし、根拠不足や代替を記録する。既存の品質条件を優先する。

同年代・同用途で移行や利用縮小の記録がある事例も比較する。依存関係、API、Pure Perl/XS、保守者交代、テスト、更新頻度、組織依存を調べ、復元性や公開勧告への対応も確認する。反例と欠測を明示し、観測した関連から因果関係を断定しない。

Compare long-lived distributions with peers of similar age and purpose, including documented transitions away from them. Record the earliest publication evidence, recent independent use and gaps separately. Review sampling bias weekly and report reproducible comparisons with limitations. Age alone cannot establish continued use, safety or abandonment.

## KPIと管理原則 / Measurements and governance

- **発見・分析：** 重点3,000件と自動分析対象の全件カバレッジを別計数。現行配布物索引を分母とし、版別・項目別の取得率、失敗、鮮度を公開。
- **品質：** Discoveryの7指標を維持。カード例の実行率100%、対象版一致は別集計、CPAN Testers報告取得率95%以上、脆弱性照合率100%、全体PASS OS10種類以上、新着週140件、独立したAPI利用10件（既存目標）。未知をゼロや安全と断定しない。
- **利用・普及：** #100の月次アクセス目標（2027年12月 Discovery延べ訪問10,000、PV15,000）。開発・QAを除外。アクセスは成果の入口で、ユニーク人数や第三者利用の証明ではない。
- **社会的成果：** Discovery #3の長期目標（独立した新規Perl採用100件、任意の公開根拠による20か国の参加・利用、独立した10のAPI連携）を維持。自主的な外部参加・再現・保守継承事例を根拠とともに記録。現時点の達成を主張しない。
- **統制：** 人気や依存数だけで評価しない。自己プロジェクトに利益相反を開示。暗号等の専門依存は品質・保守性を考慮し、単に削減しない。互換性と安全性を分離し、サポート終了・移行の案も含める。
- **報告：** 毎月1日、既存の日報で前月の実績、差、証拠、失敗、次月の具体作業を報告。四半期末に #106 の各ゲートを更新。日常の課題管理は既存Issueに記録し重複させない。公開のIssueには公開可能な成果と計画のみ。詳細アクセス数や非公開情報は本人への報告に限る。
- **制約：** 法人向けサービスは休止。無断外部連絡・有料施策・投稿・引継ぎ・リリースは行わない。GitHub canonical、既存日英Sites公開先を維持。その他の言語展開は検証済みデータへのアクセスと必要な権限が確認できた段階で進める。

## English summary

Over 2027–2029, establish an evidence-based approach to Software Longevity: prove it in Perl; publish a reproducible, bilingual evaluation methodology; then attempt limited cross-ecosystem validation. Keep automated index coverage separate from reviewed catalogue evidence. Preserve original source, release, environment, test scope, unknowns and security limitations. Document reproducibility, data portability and handoff so the next maintainer can work without relying on AI. Treat traffic as reach rather than proof of independent adoption. All targets are aspirations, not a promise of safety, compatibility, cultural change or traffic growth.

The parent issue #106 governs quarterly review. Existing repositories and issues remain the sources of implementation truth; monthly reports track outcomes with evidence and explain gaps. No unnecessary duplication or unauthorized outreach, business relaunch or release.
