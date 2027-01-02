import Foundation
@testable import HakuCore
import Testing

@Suite("Stage 22 Discover Storefront Models & Parsers")
struct Stage22DiscoverStoreTests {
    @Test("Rich itch.io RSS extracts plainTitle, imageurl, platforms, price, author, and dates while defaults stay disabled")
    func testRichItchRSSParsing() {
        let presets = GameSourceCatalog.defaultPresets()
        #expect(!presets.isEmpty)
        #expect(presets.allSatisfy { !$0.isEnabled })
        #expect(presets.first(where: { $0.id == "itch-rpg-maker" })?.urlString.contains("tag-rpgmaker.xml") == true)

        let rssXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Top free games tagged RPG Maker - itch.io</title>
            <item>
              <guid>https://racheldrawsthis.itch.io/dead-plate</guid>
              <title>Dead Plate [Free] [Role Playing] [Windows] [macOS]</title>
              <plainTitle>Dead Plate</plainTitle>
              <imageurl>https://img.itch.zone/aW1nLzEzOTExNTU0LnBuZw==/315x250%23c/9Xjwn6.png</imageurl>
              <price>$0.00</price>
              <link>https://racheldrawsthis.itch.io/dead-plate</link>
              <description><![CDATA[60s French restaurant tycoon themed rpg horror game<img src="https://img.itch.zone/fallback.png"/>]]></description>
              <pubDate>Tue, 31 Oct 2023 13:39:19 GMT</pubDate>
              <updateDate>Wed, 25 Feb 2026 17:20:38 GMT</updateDate>
              <platforms><windows>yes</windows><osx>yes</osx></platforms>
            </item>
            <item>
              <title>Fallback Cover RPG [Web]</title>
              <link>https://creator.itch.io/fallback-rpg</link>
              <description>&lt;p&gt;Hello &amp;#039;World&amp;#039;&lt;/p&gt;&lt;img src="https://img.itch.zone/desc-cover.png" /&gt;</description>
              <pubDate>Thu, 01 Jan 2026 00:00:00 GMT</pubDate>
            </item>
          </channel>
        </rss>
        """
        let items = GameSourceParser.parseRSS(Data(rssXML.utf8), source: presets[0])
        #expect(items.count == 2)

        let first = items[0]
        #expect(first.title == "Dead Plate")
        #expect(first.coverImageURL?.absoluteString.contains("9Xjwn6.png") == true)
        #expect(first.priceText == "$0.00")
        #expect(first.author == "racheldrawsthis")
        #expect(first.platforms == ["windows", "macos"])
        #expect(first.isItchIOGame)
        #expect(first.publishedAtDate != nil)
        #expect(first.updatedAtDate != nil)
        #expect(first.displayDate == first.updatedAtDate)

        let second = items[1]
        #expect(second.title == "Fallback Cover RPG [Web]")
        #expect(second.coverImageURL?.absoluteString == "https://img.itch.zone/desc-cover.png")
        #expect(second.platforms == ["web"])
        #expect(second.summary == "Hello 'World'")
    }

    @Test("JSON Catalog v2 parses artwork, screenshots, tags, platforms, and multi-language variants")
    func testJSONCatalogV2Parsing() throws {
        let source = GameCatalogSource(
            id: "community-v2",
            name: "Community v2",
            kind: .jsonCatalog,
            urlString: "https://example.com/catalog-v2.json",
            summary: "Test v2",
            tag: "RPG Maker"
        )
        let json = """
        {
          "items": [
            {
              "id": "demo-01",
              "title": "Moonlit Inn",
              "author": "Star Studio",
              "summary": "<p>Cozy mystery RPG.</p>",
              "engine": "RPG Maker MZ",
              "genre": "RPG",
              "price": "Free",
              "coverURL": "https://cdn.example.com/cover.png",
              "screenshots": ["https://cdn.example.com/shot1.png", "https://cdn.example.com/shot2.png"],
              "tags": ["mystery", "rpgmaker"],
              "platforms": ["Windows", "macOS"],
              "updatedAt": "2026-12-20T12:00:00Z",
              "pageURL": "https://example.com/moonlit-inn",
              "variants": [
                {
                  "id": "v-zh",
                  "name": "Moonlit_Inn_ZH_Win.zip",
                  "language": "zh-Hans",
                  "platform": "windows",
                  "sizeBytes": 104857600,
                  "downloadURL": "https://cdn.example.com/moonlit-zh-win.zip"
                },
                {
                  "id": "v-en",
                  "name": "Moonlit_Inn_EN_Mac.zip",
                  "languages": ["en"],
                  "platforms": ["macos"],
                  "size": "120 MB",
                  "downloadURL": "https://cdn.example.com/moonlit-en-mac.zip"
                }
              ]
            }
          ]
        }
        """
        let items = try GameSourceParser.parseJSONCatalog(Data(json.utf8), source: source)
        #expect(items.count == 1)
        let item = items[0]
        #expect(item.author == "Star Studio")
        #expect(item.coverImageURL?.absoluteString == "https://cdn.example.com/cover.png")
        #expect(item.screenshots.count == 2)
        #expect(item.platforms == ["windows", "macos"])
        #expect(item.variants.count == 2)
        #expect(item.variants[0].detectedLanguages == ["zh-Hans"])
        #expect(item.variants[0].isRecommendedForPlayfolio)
        #expect(item.directDownloadURL?.absoluteString == "https://cdn.example.com/moonlit-zh-win.zip")
    }

    @Test("itch.io data.json parser extracts game ID, authors, tags, and HD screenshots")
    func testItchGameDataJSONParsing() {
        let json = """
        {
          "id": 2343933,
          "title": "Dead Plate",
          "price": "$0.00",
          "suggested_price": "$2.00",
          "cover_image": "https://img.itch.zone/cover.png",
          "tags": ["2d", "horror", "rpgmaker"],
          "authors": [
            {"name": "racheldrawsthis", "url": "https://racheldrawsthis.itch.io"},
            {"name": "STUDIO INVESTIGRAVE", "url": "https://studio-investigrave.itch.io"}
          ],
          "screenshots": [
            "https://img.itch.zone/shot1.png",
            "https://img.itch.zone/shot2.png"
          ],
          "links": {
            "self": "https://racheldrawsthis.itch.io/dead-plate",
            "devlog": "https://racheldrawsthis.itch.io/dead-plate/devlog",
            "comments": "https://racheldrawsthis.itch.io/dead-plate/comments"
          }
        }
        """
        let meta = GameSourceParser.parseItchGameDataJSON(Data(json.utf8))
        #expect(meta != nil)
        #expect(meta?.id == 2343933)
        #expect(meta?.authors.count == 2)
        #expect(meta?.screenshots.count == 2)
        #expect(meta?.tags == ["2d", "horror", "rpgmaker"])
        #expect(meta?.devlogURL?.absoluteString == "https://racheldrawsthis.itch.io/dead-plate/devlog")
    }

    @Test("itch.io game page HTML parser extracts description, info rows, languages, and uploads")
    func testItchGamePageHTMLParsing() {
        let html = """
        <div class="formatted_description user_formatted"><p>Welcome to <strong>Bistro</strong>.</p><p>Second paragraph &amp; twist.</p></div>
        <div class="more_information_toggle"></div>
        <table>
          <tr><td>Status</td><td>Released</td></tr>
          <tr><td>Platforms</td><td><a href="#">Windows</a>, <a href="#">macOS</a></td></tr>
          <tr><td>Rating</td><td>Rated 4.8 out of 5 stars (3,407 total ratings)</td></tr>
          <tr><td>Genre</td><td>Role Playing, Visual Novel</td></tr>
          <tr><td>Languages</td><td>English, Japanese, Chinese (Simplified)</td></tr>
          <tr><td>Tags</td><td>RPG Maker, Horror</td></tr>
        </table>
        <div class="uploads">
          <div class="upload"><div class="info_column"><div class="upload_name"><strong class="name" title="DeadPlate_ZH_Win.zip">DeadPlate_ZH_Win.zip</strong> <span class="file_size"><span>962 MB</span></span> <span class="download_platforms"><span class="icon icon-windows8" title="Download for Windows"></span></span></div></div></div>
          <div class="upload"><div class="info_column"><div class="upload_name"><strong class="name" title="DEAD PLATE MAC.zip">DEAD PLATE MAC.zip</strong> <span class="file_size"><span>1 GB</span></span> <span class="download_platforms"><span class="icon icon-apple" title="Download for macOS"></span></span></div></div></div>
        </div>
        """
        let parsed = GameSourceParser.parseItchGamePageHTML(html, fallbackTitle: "Dead Plate")
        #expect(parsed.fullDescription.contains("Welcome to Bistro."))
        #expect(parsed.fullDescription.contains("Second paragraph & twist."))
        #expect(parsed.statusText == "Released")
        #expect(parsed.ratingSummary?.contains("4.8") == true)
        #expect(parsed.platforms == ["windows", "macos"])
        #expect(parsed.languages == ["en", "ja", "zh-Hans"])
        #expect(parsed.uploads.count == 2)
        #expect(parsed.uploads[0].detectedLanguages == ["zh-Hans"])
        #expect(parsed.uploads[0].isRecommendedForPlayfolio)
        #expect(parsed.uploads[0].sizeText == "962 MB")
        #expect(parsed.uploads[1].platforms == ["macos"])
    }

    @Test("itch.io search HTML parser extracts cells, cover artwork, entities, and platforms")
    func testItchSearchHTMLParsing() {
        let html = """
        <div data-game_id="2343933" class="game_cell has_cover lazy_images">
          <div class="game_thumb"><a href="https://racheldrawsthis.itch.io/dead-plate"><img data-lazy_src="https://img.itch.zone/dp.png"/></a></div>
          <div class="game_cell_data">
            <div class="game_title"><a class="title game_link" data-action="game_grid" href="https://racheldrawsthis.itch.io/dead-plate">Dead Plate &amp; More</a></div>
            <div class="game_text">A waiter&#039;s tale</div>
            <div class="game_author"><a href="https://racheldrawsthis.itch.io">racheldrawsthis</a></div>
            <div class="game_genre">Role Playing</div>
            <div class="game_platform"><span class="icon icon-windows8"></span><span class="icon icon-apple"></span></div>
          </div>
        </div>
        <div data-game_id="999" class="game_cell has_cover lazy_images">
          <div class="game_thumb"><img src="https://img.itch.zone/web.png"/></div>
          <div class="game_cell_data">
            <div class="game_title"><a href="https://dev.itch.io/web-vn" class="title game_link" data-action="game_grid">Web VN</a></div>
            <div class="game_platform"><span class="web_flag">Play in browser</span></div>
          </div>
        </div>
        """
        let items = GameSourceParser.parseItchSearchHTML(html, query: "dead plate")
        #expect(items.count == 2)
        #expect(items[0].itchGameID == 2343933)
        #expect(items[0].title == "Dead Plate & More")
        #expect(items[0].summary == "A waiter's tale")
        #expect(items[0].coverImageURL?.absoluteString == "https://img.itch.zone/dp.png")
        #expect(items[0].platforms == ["windows", "macos"])
        #expect(items[1].title == "Web VN")
        #expect(items[1].platforms == ["web"])
    }

    @Test("detectLanguages handles CJK/Latin tokens without false positives on engine or open")
    func testDetectLanguagesPrecision() {
        #expect(GameSourceParser.detectLanguages(from: "MyGame_CHS_v1.zip") == ["zh-Hans"])
        #expect(GameSourceParser.detectLanguages(from: "Novel [繁中][Win].zip") == ["zh-Hant"])
        #expect(GameSourceParser.detectLanguages(from: "RPG_JP_EN.zip").contains("ja"))
        #expect(GameSourceParser.detectLanguages(from: "RPG_JP_EN.zip").contains("en"))
        #expect(GameSourceParser.detectLanguages(from: "VisualNovel_Korean.zip") == ["ko"])
        #expect(GameSourceParser.detectLanguages(from: "OpenEngine_Build_1.0.zip").isEmpty)
        #expect(GameSourceParser.detectLanguages(from: "Adventure_Screen.zip").isEmpty)
    }

    @Test("paginatedURL handles page 1, page 2, query params, and {page} placeholders")
    func testPaginatedURL() {
        let itch = GameSourceCatalog.defaultPresets()[0]
        #expect(GameSourceParser.paginatedURL(for: itch, page: 1)?.absoluteString == "https://itch.io/games/free/tag-rpgmaker.xml")
        #expect(GameSourceParser.paginatedURL(for: itch, page: 2)?.absoluteString == "https://itch.io/games/free/tag-rpgmaker.xml?page=2")

        let custom = GameCatalogSource(
            id: "paged-json",
            name: "Paged JSON",
            kind: .jsonCatalog,
            urlString: "https://example.com/feed.json?p={page}",
            summary: "",
            tag: "Indie"
        )
        #expect(GameSourceParser.paginatedURL(for: custom, page: 3)?.absoluteString == "https://example.com/feed.json?p=3")

        let staticJSON = GameCatalogSource(
            id: "static-json",
            name: "Static JSON",
            kind: .jsonCatalog,
            urlString: "https://example.com/feed.json",
            summary: "",
            tag: "Indie"
        )
        #expect(GameSourceParser.paginatedURL(for: staticJSON, page: 2) == nil)
    }
}
