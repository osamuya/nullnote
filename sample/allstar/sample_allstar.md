# Markdown記法のサンプル（All Stars）

![test](https://sabanote.com/wp-content/uploads/2026/08/ogp_blog_v1-1-1024x538.png)  

## h1からh6の見出し
htmlでいうところのh1からh6の見出しが描けます。`#`をその数だけ記述する様式です。  
```
# タイトルh1
## タイトルh2
### タイトルh3
#### タイトルh4
##### タイトルh5
###### タイトルh6
```

## 強調・装飾

### 太字
**レオナルド**はルネサンス期を代表する芸術家である。
```
**レオナルド**はルネサンス期を代表する芸術家である。
```

### 斜体
*モナ・リザ*は、ルーヴル美術館に所蔵されている。
```
*モナ・リザ*は、ルーヴル美術館に所蔵されている。
```

アスタリスクの代わりにアンダースコアでも書けます。

_最後の晩餐_は、サンタ・マリア・デッレ・グラツィエ修道院の壁画である。
```
_最後の晩餐_は、サンタ・マリア・デッレ・グラツィエ修道院の壁画である。
```

### 太字＋斜体
レオナルドは***万能の天才***と称される。
```
レオナルドは***万能の天才***と称される。
```

### インラインコード
バッククォートで囲んだ部分は、記号をそのまま文字として見せます。手稿の文字は `鏡文字` で書かれている。`**太字にならない**`
```
手稿の文字は `鏡文字` で書かれている。`**太字にならない**`
```

## リスト

### 箇条書き（順序なし）
- 絵画
  - モナ・リザ
  - 最後の晩餐
    - サンタ・マリア・デッレ・グラツィエ修道院の壁画
- 解剖学
- 飛行機械
* 行頭は `*` でも書ける
+ 行頭は `+` でも書ける
```
- 絵画
  - モナ・リザ
  - 最後の晩餐
    - サンタ・マリア・デッレ・グラツィエ修道院の壁画
- 解剖学
- 飛行機械
* 行頭は `*` でも書ける
+ 行頭は `+` でも書ける
```

### 番号付きリスト（順序あり）
1. 1452年 ヴィンチ村で生まれる
2. 1466年頃 ヴェロッキオ工房に入門する
3. 1482年 ミラノ公国へ移る
   1. ルドヴィーコ・スフォルツァの宮廷に迎えられる
   2. 『最後の晩餐』を描く
4. 1516年 フランソワ1世に招かれてフランスへ移る

番号は途中からでも始められます。

7. 1519年 クルーの館で亡くなる
8. アンボワーズ城の礼拝堂に葬られる
```
1. 1452年 ヴィンチ村で生まれる
2. 1466年頃 ヴェロッキオ工房に入門する
3. 1482年 ミラノ公国へ移る
   1. ルドヴィーコ・スフォルツァの宮廷に迎えられる
   2. 『最後の晩餐』を描く
4. 1516年 フランソワ1世に招かれてフランスへ移る

7. 1519年 クルーの館で亡くなる
8. アンボワーズ城の礼拝堂に葬られる
```

## 引用
> レオナルドは、手稿の余白に「メディチが私を創り、そしてメディチが私を台無しにした」と書いたとされる。
>
> > 引用の中に引用を入れることもできる。
>
> - 引用の中のリスト
> - **太字**も使える
```
> レオナルドは、手稿の余白に「メディチが私を創り、そしてメディチが私を台無しにした」と書いたとされる。
>
> > 引用の中に引用を入れることもできる。
>
> - 引用の中のリスト
> - **太字**も使える
```

## コードブロック（フェンス記法）
バッククォート3つで囲みます。最初の行に言語の名前を書くと色が付きます。

```swift
// レオナルドの主な作品
struct Painting {
    let title: String
    let year: Int
    let museum: String
}

let monaLisa = Painting(title: "モナ・リザ", year: 1503, museum: "ルーヴル美術館")
print("\(monaLisa.title)（\(monaLisa.year)年頃）")
```

```python
# 生年と没年から亡くなったときの年齢を出す
born, died = 1452, 1519
print(f"{died - born}歳で亡くなった")
```

````
```swift
// レオナルドの主な作品
struct Painting {
    let title: String
    let year: Int
    let museum: String
}
```
````

1行がとても長いコードは、HTML では横に送り、PDF では頁の幅で折り返します。

```
let manuscripts = ["アトランティコ手稿", "アランデル手稿", "レスター手稿", "パリ手稿", "トリヴルツィオ手稿", "マドリッド手稿", "鳥の飛翔に関する手稿", "ウィンザー素描集"]
```

チルダ3つでも囲めます。

~~~
~~~ で囲んだコードブロック
~~~

## 分割線（水平線）
上の段落。

---

ハイフン・アスタリスク・アンダースコアを3つ以上並べます。

***

___

下の段落。
```
---
***
___
```

## リンク

### いろいろなリンク
- 文の中のリンク: [レオナルド・ダ・ヴィンチ（Wikipedia）](https://ja.wikipedia.org/wiki/%E3%83%AC%E3%82%AA%E3%83%8A%E3%83%AB%E3%83%89%E3%83%BB%E3%83%80%E3%83%BB%E3%83%B4%E3%82%A3%E3%83%B3%E3%83%81)
- 題（マウスを載せると出る文字）付き: [ルーヴル美術館](https://www.louvre.fr/ "パリにある美術館")
- 山括弧で囲んだ URL: <https://www.louvre.fr/>
- そのまま書いた URL: https://www.louvre.fr/
- 参照の形: [ウフィツィ美術館][uffizi] には『受胎告知』がある

[uffizi]: https://www.uffizi.it/ "フィレンツェにある美術館"

```
- 文の中のリンク: [レオナルド・ダ・ヴィンチ（Wikipedia）](https://ja.wikipedia.org/wiki/...)
- 題（マウスを載せると出る文字）付き: [ルーヴル美術館](https://www.louvre.fr/ "パリにある美術館")
- 山括弧で囲んだ URL: <https://www.louvre.fr/>
- そのまま書いた URL: https://www.louvre.fr/
- 参照の形: [ウフィツィ美術館][uffizi] には『受胎告知』がある

[uffizi]: https://www.uffizi.it/ "フィレンツェにある美術館"
```

### 文書の中のリンク（アンカーリンク）
見出しの名前を `#` のあとに書くと、同じ文書の見出しへ飛びます。

- [Mermaid へ飛ぶ](#mermaid)
- [脚注へ飛ぶ](#脚注フットノート)
- [生HTMLの埋め込みへ飛ぶ](#生htmlの埋め込み)
- [無い見出しへのリンク](#無い見出し)
```
- [Mermaid へ飛ぶ](#mermaid)
- [脚注へ飛ぶ](#脚注フットノート)
- [生HTMLの埋め込みへ飛ぶ](#生htmlの埋め込み)
- [無い見出しへのリンク](#無い見出し)
```

## 画像

### 手元の画像
![モナ・リザ](img/mona_lisa.jpg "モナ・リザ（ルーヴル美術館）")
```
![モナ・リザ](img/mona_lisa.jpg "モナ・リザ（ルーヴル美術館）")
```

### 並べた画像
画像だけを並べた段落は、横に並びます。

![モナ・リザ](img/mona_lisa.jpg) ![自画像とされる素描](img/self_portrait.jpg) ![アテナイの学堂のプラトン](img/plato.jpg)
```
![モナ・リザ](img/mona_lisa.jpg) ![自画像とされる素描](img/self_portrait.jpg) ![アテナイの学堂のプラトン](img/plato.jpg)
```

### 日本語と空白の入った名前の画像（SVG）
![ウィトルウィウス的人体図ふうの絵](<img/ウィトルウィウス 風.svg>)
```
![ウィトルウィウス的人体図ふうの絵](<img/ウィトルウィウス 風.svg>)
```

### 置き方の指定（Nullnote の拡張）
画像のすぐ後ろに `{.center}` と書くと幅いっぱいで中央に、`{.thumbnail}` と書くと小さな正方形になります。Markdown の標準ではないので、ほかのツールでは `{.center}` の文字がそのまま見えます。

![自画像とされる素描](img/self_portrait.jpg){.center}

![モナ・リザ](img/mona_lisa.jpg){.thumbnail} ![アテナイの学堂のプラトン](img/plato.jpg){.thumbnail}
```
![自画像とされる素描](img/self_portrait.jpg){.center}

![モナ・リザ](img/mona_lisa.jpg){.thumbnail} ![アテナイの学堂のプラトン](img/plato.jpg){.thumbnail}
```

### https の画像
![モナ・リザ（ウィキメディア・コモンズ）](https://upload.wikimedia.org/wikipedia/commons/thumb/e/ec/Mona_Lisa%2C_by_Leonardo_da_Vinci%2C_from_C2RMF_retouched.jpg/330px-Mona_Lisa%2C_by_Leonardo_da_Vinci%2C_from_C2RMF_retouched.jpg)
```
![モナ・リザ（ウィキメディア・コモンズ）](https://upload.wikimedia.org/wikipedia/commons/thumb/e/ec/Mona_Lisa%2C_by_Leonardo_da_Vinci%2C_from_C2RMF_retouched.jpg/330px-...)
```

### 無い画像
ファイルが無いと、代わりの文字（alt）が出ます。

![失われた『アンギアーリの戦い』](img/anghiari.jpg)
```
![失われた『アンギアーリの戦い』](img/anghiari.jpg)
```

## 改行・エスケープ

### 改行
行末に半角スペースを2つ置くと、その位置で改行します。  
この行は、前の行の末尾に半角スペースが2つあります。
行末にバックスラッシュを置いても改行します。\
この行は、前の行の末尾にバックスラッシュがあります。
何も付けずに改行した行は、設定の「改行の扱い」しだいで、前の行につながるか、折り返すか、段落が分かれます。

空行を挟むと段落が分かれます。
```
行末に半角スペースを2つ置くと、その位置で改行します。␣␣
この行は、前の行の末尾に半角スペースが2つあります。
行末にバックスラッシュを置いても改行します。\
この行は、前の行の末尾にバックスラッシュがあります。
何も付けずに改行した行は、設定の「改行の扱い」しだいで、前の行につながるか、折り返すか、段落が分かれます。

空行を挟むと段落が分かれます。
```

### エスケープ
記号の前にバックスラッシュを置くと、記号のまま見せます。

\*太字にならない\* \_斜体にならない\_ \# 見出しにならない \[リンクにならない\](https://example.com) \`コードにならない\` 1\. 番号付きリストにならない

不等号やアンパサンドは、そのまま書いても文字として見えます: 5 < 7 & 7 > 5
```
\*太字にならない\* \_斜体にならない\_ \# 見出しにならない \[リンクにならない\](https://example.com) \`コードにならない\` 1\. 番号付きリストにならない
```

## 打ち消し線（取り消し線）
『東方三博士の礼拝』は~~完成した~~未完に終わった。
```
『東方三博士の礼拝』は~~完成した~~未完に終わった。
```

## テーブル（表）

### 主な絵画
| 作品 | 制作年 | 所蔵 | 備考 |
| --- | :---: | --- | ---: |
| キリストの洗礼 | 1472〜1475年頃 | ウフィツィ美術館 | ヴェロッキオとの合作 |
| 受胎告知 | 1475〜1485年 | ウフィツィ美術館 | |
| 荒野の聖ヒエロニムス | 1480年頃 | ヴァチカン宮殿 | 未完 |
| 東方三博士の礼拝 | 1481年 | ウフィツィ美術館 | 未完 |
| 岩窟の聖母 | 1483〜1486年 | ルーヴル美術館 | |
| 最後の晩餐 | 1495〜1498年 | サンタ・マリア・デッレ・グラツィエ修道院 | 壁画 |
| モナ・リザ | 1503〜1507年 | ルーヴル美術館 | |
| 洗礼者聖ヨハネ | 1513〜1516年 | ルーヴル美術館 | |
```
| 作品 | 制作年 | 所蔵 | 備考 |
| --- | :---: | --- | ---: |
| キリストの洗礼 | 1472〜1475年頃 | ウフィツィ美術館 | ヴェロッキオとの合作 |
| 受胎告知 | 1475〜1485年 | ウフィツィ美術館 | |
```

2行目の `:---:` は中央揃え、`---:` は右揃えです。

### 表の中の書式
| 人物 | 関係 |
| --- | --- |
| **ヴェロッキオ** | 師。*工房*で修業した |
| `ルカ・パチョーリ` | 数学と複式簿記を教えた |
| [フランソワ1世](https://ja.wikipedia.org/wiki/%E3%83%95%E3%83%A9%E3%83%B3%E3%82%BD%E3%83%AF1%E4%B8%96_(%E3%83%95%E3%83%A9%E3%83%B3%E3%82%B9%E7%8E%8B)) | 晩年の庇護者 |
| ミケランジェロ | ~~友人~~ ライバル |
| 縦線の文字 | `\|` と書くと表の区切りにならない |
```
| 人物 | 関係 |
| --- | --- |
| **ヴェロッキオ** | 師。*工房*で修業した |
| `ルカ・パチョーリ` | 数学と複式簿記を教えた |
| ミケランジェロ | ~~友人~~ ライバル |
| 縦線の文字 | `\|` と書くと表の区切りにならない |
```

## タスクリスト（チェックボックス）
- [x] 『最後の晩餐』を描く
- [x] 『モナ・リザ』を描き始める
- [ ] 『東方三博士の礼拝』を仕上げる
- [ ] 『アンギアーリの戦い』を仕上げる
  - [x] 下絵を描く
  - [ ] 壁画を仕上げる
```
- [x] 『最後の晩餐』を描く
- [x] 『モナ・リザ』を描き始める
- [ ] 『東方三博士の礼拝』を仕上げる
- [ ] 『アンギアーリの戦い』を仕上げる
  - [x] 下絵を描く
  - [ ] 壁画を仕上げる
```

## 脚注（フットノート）
レオナルドの手稿は約13,000ページに及ぶ[^1]。文字のほとんどは鏡文字で書かれている[^mirror]。

[^1]: 科学や工学の記録とドローイングが残る。
[^mirror]: 秘密主義だったからという説と、左利きだったからという説がある。
```
レオナルドの手稿は約13,000ページに及ぶ[^1]。文字のほとんどは鏡文字で書かれている[^mirror]。

[^1]: 科学や工学の記録とドローイングが残る。
[^mirror]: 秘密主義だったからという説と、左利きだったからという説がある。
```

## Mermaid
コードブロックの言語を `mermaid` にすると、図になります。

### フローチャート（flowchart）
```mermaid
flowchart LR
    A[ヴィンチ村<br>1452年] --> B[フィレンツェ<br>ヴェロッキオ工房]
    B --> C[ミラノ<br>スフォルツァ家]
    C -->|1499年 戦争| D[ヴェネツィア]
    D --> E[フィレンツェ]
    E --> F{招かれる}
    F -->|1516年| G[フランス<br>クルーの館]
```
````
```mermaid
flowchart LR
    A[ヴィンチ村<br>1452年] --> B[フィレンツェ<br>ヴェロッキオ工房]
    B --> C[ミラノ<br>スフォルツァ家]
    C -->|1499年 戦争| D[ヴェネツィア]
    D --> E[フィレンツェ]
    E --> F{招かれる}
    F -->|1516年| G[フランス<br>クルーの館]
```
````

`graph` と書いても同じです。

```mermaid
graph TD
    師[ヴェロッキオ] --> レオナルド
    レオナルド --> サライ
    レオナルド --> メルツィ
```
````
```mermaid
graph TD
    師[ヴェロッキオ] --> レオナルド
    レオナルド --> サライ
    レオナルド --> メルツィ
```
````

### シーケンス図（sequenceDiagram）
```mermaid
sequenceDiagram
    participant L as ロレンツォ・デ・メディチ
    participant V as レオナルド
    participant S as ルドヴィーコ・スフォルツァ
    L->>V: ミラノへの使者を頼む
    V->>S: ミラノ公国に着く（1482年）
    S->>V: 『最後の晩餐』を頼む
    V-->>S: 壁画を描き上げる（1498年）
```
````
```mermaid
sequenceDiagram
    participant L as ロレンツォ・デ・メディチ
    participant V as レオナルド
    participant S as ルドヴィーコ・スフォルツァ
    L->>V: ミラノへの使者を頼む
    V->>S: ミラノ公国に着く（1482年）
    S->>V: 『最後の晩餐』を頼む
    V-->>S: 壁画を描き上げる（1498年）
```
````

### クラス図（classDiagram）
```mermaid
classDiagram
    class 作品 {
        +String 題名
        +int 制作年
    }
    class 絵画 {
        +String 所蔵
    }
    class 手稿 {
        +int ページ数
        +鏡文字で読む()
    }
    作品 <|-- 絵画
    作品 <|-- 手稿
```
````
```mermaid
classDiagram
    class 作品 {
        +String 題名
        +int 制作年
    }
    class 絵画 {
        +String 所蔵
    }
    class 手稿 {
        +int ページ数
        +鏡文字で読む()
    }
    作品 <|-- 絵画
    作品 <|-- 手稿
```
````

### 状態遷移図（stateDiagram-v2）
```mermaid
stateDiagram-v2
    [*] --> 依頼
    依頼 --> 制作中
    制作中 --> 完成
    制作中 --> 未完: 移動・戦争
    完成 --> [*]
    未完 --> [*]
```
````
```mermaid
stateDiagram-v2
    [*] --> 依頼
    依頼 --> 制作中
    制作中 --> 完成
    制作中 --> 未完: 移動・戦争
    完成 --> [*]
    未完 --> [*]
```
````

### ER 図（erDiagram）
```mermaid
erDiagram
    画家 ||--o{ 絵画 : 描く
    美術館 ||--o{ 絵画 : 所蔵する
    画家 }o--o{ パトロン : 仕える
```
````
```mermaid
erDiagram
    画家 ||--o{ 絵画 : 描く
    美術館 ||--o{ 絵画 : 所蔵する
    画家 }o--o{ パトロン : 仕える
```
````

### ユーザージャーニー（journey）
```mermaid
journey
    title ミラノでの日々
    section 宮廷
      祝宴の演出: 4: レオナルド
      騎馬像の構想: 3: レオナルド
    section 修道院
      最後の晩餐を描く: 5: レオナルド
      壁画の傷みを知る: 1: レオナルド
```
````
```mermaid
journey
    title ミラノでの日々
    section 宮廷
      祝宴の演出: 4: レオナルド
      騎馬像の構想: 3: レオナルド
    section 修道院
      最後の晩餐を描く: 5: レオナルド
      壁画の傷みを知る: 1: レオナルド
```
````

### ガントチャート（gantt）
```mermaid
gantt
    title 主な作品の制作期間
    dateFormat YYYY
    axisFormat %Y
    section フィレンツェ
    受胎告知      :1475, 1485
    東方三博士の礼拝 :1481, 1482
    section ミラノ
    岩窟の聖母     :1483, 1486
    最後の晩餐     :1495, 1498
    section その後
    モナ・リザ     :1503, 1507
    洗礼者聖ヨハネ  :1513, 1516
```
````
```mermaid
gantt
    title 主な作品の制作期間
    dateFormat YYYY
    axisFormat %Y
    section フィレンツェ
    受胎告知      :1475, 1485
    東方三博士の礼拝 :1481, 1482
    section ミラノ
    岩窟の聖母     :1483, 1486
    最後の晩餐     :1495, 1498
    section その後
    モナ・リザ     :1503, 1507
    洗礼者聖ヨハネ  :1513, 1516
```
````

### 円グラフ（pie）
```mermaid
pie title 主な絵画8点の所蔵先
    "ウフィツィ美術館" : 3
    "ルーヴル美術館" : 3
    "ヴァチカン宮殿" : 1
    "サンタ・マリア・デッレ・グラツィエ修道院" : 1
```
````
```mermaid
pie title 主な絵画8点の所蔵先
    "ウフィツィ美術館" : 3
    "ルーヴル美術館" : 3
    "ヴァチカン宮殿" : 1
    "サンタ・マリア・デッレ・グラツィエ修道院" : 1
```
````

### 象限チャート（quadrantChart）
値は書き方の例として置いたもので、記事にある数字ではありません。

```mermaid
quadrantChart
    title 作品の大きさと完成度（例）
    x-axis 小さい --> 大きい
    y-axis 未完 --> 完成
    quadrant-1 大作の完成品
    quadrant-2 小品の完成品
    quadrant-3 小品の未完
    quadrant-4 大作の未完
    最後の晩餐: [0.9, 0.8]
    モナ・リザ: [0.3, 0.9]
    東方三博士の礼拝: [0.7, 0.2]
    荒野の聖ヒエロニムス: [0.4, 0.25]
```
````
```mermaid
quadrantChart
    title 作品の大きさと完成度（例）
    x-axis 小さい --> 大きい
    y-axis 未完 --> 完成
    quadrant-1 大作の完成品
    quadrant-2 小品の完成品
    quadrant-3 小品の未完
    quadrant-4 大作の未完
    最後の晩餐: [0.9, 0.8]
    モナ・リザ: [0.3, 0.9]
    東方三博士の礼拝: [0.7, 0.2]
    荒野の聖ヒエロニムス: [0.4, 0.25]
```
````

### 要求図（requirementDiagram）
日本語の名前は `"…"` で囲みます。

```mermaid
requirementDiagram
    requirement "空を飛ぶ" {
        id: 1
        text: "人が鳥のように空を飛ぶ"
        risk: high
        verifymethod: test
    }
    element "羽ばたき機" {
        type: "設計図"
    }
    "羽ばたき機" - satisfies -> "空を飛ぶ"
```
````
```mermaid
requirementDiagram
    requirement "空を飛ぶ" {
        id: 1
        text: "人が鳥のように空を飛ぶ"
        risk: high
        verifymethod: test
    }
    element "羽ばたき機" {
        type: "設計図"
    }
    "羽ばたき機" - satisfies -> "空を飛ぶ"
```
````

### Git グラフ（gitGraph）
```mermaid
gitGraph
    commit id: "ヴィンチ村"
    commit id: "ヴェロッキオ工房"
    branch milan
    commit id: "最後の晩餐"
    checkout main
    commit id: "受胎告知"
    merge milan
    commit id: "モナ・リザ"
```
````
```mermaid
gitGraph
    commit id: "ヴィンチ村"
    commit id: "ヴェロッキオ工房"
    branch milan
    commit id: "最後の晩餐"
    checkout main
    commit id: "受胎告知"
    merge milan
    commit id: "モナ・リザ"
```
````

### C4 図（C4Context）
```mermaid
C4Context
    title レオナルドの工房のまわり
    Person(leonardo, "レオナルド", "画家・技術者")
    Person(melzi, "メルツィ", "弟子")
    System(workshop, "工房", "絵画と素描")
    System_Ext(court, "ミラノの宮廷", "注文主")
    Rel(leonardo, workshop, "描く")
    Rel(melzi, workshop, "手伝う")
    Rel(court, leonardo, "頼む")
```
````
```mermaid
C4Context
    title レオナルドの工房のまわり
    Person(leonardo, "レオナルド", "画家・技術者")
    Person(melzi, "メルツィ", "弟子")
    System(workshop, "工房", "絵画と素描")
    System_Ext(court, "ミラノの宮廷", "注文主")
    Rel(leonardo, workshop, "描く")
    Rel(melzi, workshop, "手伝う")
    Rel(court, leonardo, "頼む")
```
````

### マインドマップ（mindmap）
```mermaid
mindmap
  root((レオナルド))
    絵画
      モナ・リザ
      最後の晩餐
    科学
      解剖学
      光学
      流体力学
    工学
      飛行機械
      橋の設計
    手稿
      鏡文字
```
````
```mermaid
mindmap
  root((レオナルド))
    絵画
      モナ・リザ
      最後の晩餐
    科学
      解剖学
      光学
      流体力学
    工学
      飛行機械
      橋の設計
    手稿
      鏡文字
```
````

### タイムライン（timeline）
```mermaid
timeline
    title レオナルドの生涯
    1452 : ヴィンチ村で生まれる
    1466 : ヴェロッキオ工房に入門
    1482 : ミラノ公国へ
    1500 : フィレンツェに戻る
    1516 : フランスへ招かれる
    1519 : クルーの館で死去
```
````
```mermaid
timeline
    title レオナルドの生涯
    1452 : ヴィンチ村で生まれる
    1466 : ヴェロッキオ工房に入門
    1482 : ミラノ公国へ
    1500 : フィレンツェに戻る
    1516 : フランスへ招かれる
    1519 : クルーの館で死去
```
````

### サンキー図（sankey）
主な絵画8点を、描いた町から今の所蔵先へつなぎました。サンキー図は、名前に日本語やアクセント付きの文字を使えません（mermaid 12.0.0 の決まり。引用符で囲んでも読めない）。

```mermaid
sankey
Florence,Uffizi Gallery,3
Florence,Vatican,1
Milan,Louvre,1
Milan,Santa Maria delle Grazie,1
Florence,Louvre,1
Rome,Louvre,1
```
````
```mermaid
sankey
Florence,Uffizi Gallery,3
Florence,Vatican,1
Milan,Louvre,1
Milan,Santa Maria delle Grazie,1
Florence,Louvre,1
Rome,Louvre,1
```
````

### XY チャート（xychart）
```mermaid
xychart
    title "出来事のあった年の年齢"
    x-axis [1452, 1466, 1482, 1500, 1516, 1519]
    y-axis "年齢" 0 --> 70
    bar [0, 14, 30, 48, 64, 67]
    line [0, 14, 30, 48, 64, 67]
```
````
```mermaid
xychart
    title "出来事のあった年の年齢"
    x-axis [1452, 1466, 1482, 1500, 1516, 1519]
    y-axis "年齢" 0 --> 70
    bar [0, 14, 30, 48, 64, 67]
    line [0, 14, 30, 48, 64, 67]
```
````

### ブロック図（block）
```mermaid
block
    columns 3
    工房:3
    絵画 素描 彫刻
    依頼主:3
```
````
```mermaid
block
    columns 3
    工房:3
    絵画 素描 彫刻
    依頼主:3
```
````

### パケット図（packet）
```mermaid
packet
    title 手稿のページ（例）
    0-15: "素描"
    16-31: "鏡文字の覚え書き"
    32-47: "計算"
    48-63: "余白のメモ"
```
````
```mermaid
packet
    title 手稿のページ（例）
    0-15: "素描"
    16-31: "鏡文字の覚え書き"
    32-47: "計算"
    48-63: "余白のメモ"
```
````

### カンバン（kanban）
```mermaid
kanban
  依頼
    a1[アンギアーリの戦い]
  制作中
    b1[モナ・リザ]
  未完
    c1[東方三博士の礼拝]
    c2[荒野の聖ヒエロニムス]
  完成
    d1[最後の晩餐]
```
````
```mermaid
kanban
  依頼
    a1[アンギアーリの戦い]
  制作中
    b1[モナ・リザ]
  未完
    c1[東方三博士の礼拝]
    c2[荒野の聖ヒエロニムス]
  完成
    d1[最後の晩餐]
```
````

### ツリーマップ（treemap）
```mermaid
treemap
"主な絵画"
    "ウフィツィ美術館"
        "キリストの洗礼": 1
        "受胎告知": 1
        "東方三博士の礼拝": 1
    "ルーヴル美術館"
        "岩窟の聖母": 1
        "モナ・リザ": 1
        "洗礼者聖ヨハネ": 1
    "そのほか"
        "荒野の聖ヒエロニムス": 1
        "最後の晩餐": 1
```
````
```mermaid
treemap
"主な絵画"
    "ウフィツィ美術館"
        "キリストの洗礼": 1
        "受胎告知": 1
        "東方三博士の礼拝": 1
    "ルーヴル美術館"
        "岩窟の聖母": 1
        "モナ・リザ": 1
        "洗礼者聖ヨハネ": 1
    "そのほか"
        "荒野の聖ヒエロニムス": 1
        "最後の晩餐": 1
```
````

### アーキテクチャ図（architecture-beta）
使えるアイコンは `cloud`・`database`・`disk`・`internet`・`server` です。

```mermaid
architecture-beta
    group milan(cloud)[ミラノ]
    service court(server)[宮廷] in milan
    service convent(database)[修道院] in milan
    service notes(disk)[手稿]
    court:R -- L:convent
    convent:B -- T:notes
```
````
```mermaid
architecture-beta
    group milan(cloud)[ミラノ]
    service court(server)[宮廷] in milan
    service convent(database)[修道院] in milan
    service notes(disk)[手稿]
    court:R -- L:convent
    convent:B -- T:notes
```
````

### レーダーチャート（radar-beta）
値は書き方の例として置いたもので、記事にある数字ではありません。日本語の名前は `id["名前"]` の形で書きます。

```mermaid
radar-beta
    title 分野の広がり（例）
    axis paint["絵画"], anatomy["解剖学"], engineering["工学"], optics["光学"], maps["地図"]
    curve leonardo["レオナルド"]{5, 4, 4, 3, 3}
    max 5
```
````
```mermaid
radar-beta
    title 分野の広がり（例）
    axis paint["絵画"], anatomy["解剖学"], engineering["工学"], optics["光学"], maps["地図"]
    curve leonardo["レオナルド"]{5, 4, 4, 3, 3}
    max 5
```
````

### ベン図（venn-beta）
日本語の名前は `id["名前"]` の形で書きます。

```mermaid
venn-beta
    set art["芸術家"]
    set science["科学者"]
    set engineering["技術者"]
    union art,science,engineering["レオナルド"]
```
````
```mermaid
venn-beta
    set art["芸術家"]
    set science["科学者"]
    set engineering["技術者"]
    union art,science,engineering["レオナルド"]
```
````

### 特性要因図（ishikawa）
```mermaid
ishikawa
『東方三博士の礼拝』が未完に終わった
  移動
    ミラノへ移った
  依頼
    次の依頼が来た
  技法
    構想が大きかった
```
````
```mermaid
ishikawa
『東方三博士の礼拝』が未完に終わった
  移動
    ミラノへ移った
  依頼
    次の依頼が来た
  技法
    構想が大きかった
```
````

## 数式
`$` で囲むと文の中の数式、`$$` で囲むとその行だけの数式になる書き方です（GitHub などで使えます）。

黄金比は $\varphi = \frac{1 + \sqrt{5}}{2}$ と表される。

$$
\varphi = \frac{1 + \sqrt{5}}{2} \approx 1.618
$$

コードブロックの言語を `math` にする書き方もあります。

```math
a^2 + b^2 = c^2
```
````
黄金比は $\varphi = \frac{1 + \sqrt{5}}{2}$ と表される。

$$
\varphi = \frac{1 + \sqrt{5}}{2} \approx 1.618
$$

```math
a^2 + b^2 = c^2
```
````

## GitHub アラート（Callout）
> [!NOTE]
> レオナルドの手稿は約13,000ページに及ぶ。

> [!TIP]
> 手稿は鏡に映すと読みやすい。

> [!IMPORTANT]
> 『最後の晩餐』は壁画で、修道院から動かせない。

> [!WARNING]
> 『最後の晩餐』は描いた当時から絵の具がはがれやすかった。

> [!CAUTION]
> 『アンギアーリの戦い』は今は見られない。
```
> [!NOTE]
> レオナルドの手稿は約13,000ページに及ぶ。

> [!TIP]
> 手稿は鏡に映すと読みやすい。

> [!IMPORTANT]
> 『最後の晩餐』は壁画で、修道院から動かせない。

> [!WARNING]
> 『最後の晩餐』は描いた当時から絵の具がはがれやすかった。

> [!CAUTION]
> 『アンギアーリの戦い』は今は見られない。
```

## 生HTMLの埋め込み
Markdown の中に HTML をそのまま書けます。Nullnote のプレビューではコードのまま見え、書き出した HTML と PDF の中で効きます。

<details>
<summary>弟子のサライについて（押すと開く）</summary>

サライ（ジャン・ジャコモ・カプロッティ）は弟子で助手。金品を盗んだこともあったが、レオナルドは30年にわたって住まわせた。

</details>

文の中のタグ: <kbd>⌘</kbd> + <kbd>P</kbd>、<mark>万能の天才</mark>、H<sub>2</sub>O、1<sup>st</sup>、<span style="color: #a0522d;">セピア色の文字</span>

<div align="center">
  <img src="img/self_portrait.jpg" alt="自画像とされる素描" width="120">
  <p><small>自画像とされる素描</small></p>
</div>

<!-- このコメントは、プレビューにも書き出した HTML にも出ない -->

```
<details>
<summary>弟子のサライについて（押すと開く）</summary>

サライ（ジャン・ジャコモ・カプロッティ）は弟子で助手。金品を盗んだこともあったが、レオナルドは30年にわたって住まわせた。

</details>

文の中のタグ: <kbd>⌘</kbd> + <kbd>P</kbd>、<mark>万能の天才</mark>、H<sub>2</sub>O、1<sup>st</sup>、<span style="color: #a0522d;">セピア色の文字</span>

<div align="center">
  <img src="img/self_portrait.jpg" alt="自画像とされる素描" width="120">
  <p><small>自画像とされる素描</small></p>
</div>

<!-- このコメントは、プレビューにも書き出した HTML にも出ない -->
```
