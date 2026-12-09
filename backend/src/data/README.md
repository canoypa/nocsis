# 出典

`municipalities.json` は `scripts/generate_municipalities.ts` で、次のデータを加工して作成したものです。国や府省が作成したものではありません。

- 「全国地方公共団体コード」(総務省) (https://www.soumu.go.jp/denshijiti/code.html) を加工して作成。市区町村のコードと名前に使っています。
- 「統計トピックスNo.135 我が国の人口重心 −令和2年国勢調査結果から−」(総務省統計局) (https://www.stat.go.jp/data/kokusei/topics/topi135.html) を加工して作成。市区町村の座標に使っています。
- 「国土数値情報 (行政区域データ)」(国土交通省) (https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N03-2025.html) をもとに作成。人口重心の無い市区町村の座標と、同じ名前の市区町村を見分ける郡名に使っています。
