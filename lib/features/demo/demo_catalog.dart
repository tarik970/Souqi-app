/// DEMO MODE (app 1.2.0): what the demo shops sell and to whom — the made-up
/// catalogs, customers and shop names of the three shop types, in the three
/// languages. Pure data; `demo_seeder.dart` turns it into a year of rows.
///
/// PRICES are written once, in US cents, as "about what this costs": the
/// seeder turns them into round prices of the demo shop's own currency.
library;

/// The kind of shop a demo shows.
enum DemoShopType {
  grocery('GROCERY'),
  cards('CARDS'),
  wholesale('WHOLESALE');

  const DemoShopType(this.db);

  /// The value of the `shop_type` setting.
  final String db;
}

/// The languages a demo can be in: the three of the app.
const List<String> demoLanguages = ['ar', 'en', 'tr'];

/// The unit a demo product is sold by (the preset units of a new shop).
enum DemoUnit {
  kg(1),
  bag(3),
  piece(4),
  box(5),
  liter(6);

  const DemoUnit(this.presetId);

  /// The id the preset unit has in every new database.
  final int presetId;
}

/// What a demo product is.
enum DemoKind {
  goods,

  /// A prepaid card: a SERVICE sold from code stock.
  card,

  /// A service without stock (a repair, a setup fee).
  service,
}

/// One product of a demo catalog.
class DemoProduct {
  const DemoProduct(
    this.ar,
    this.en,
    this.tr,
    this.cents, {
    this.unit = DemoUnit.piece,
    this.kind = DemoKind.goods,
    this.marginBp = 1800,
    this.hasCost = true,
    this.foreign = false,
    this.weight = 10,
    this.taxBp,
    this.packOf,
    this.packHasOwnCost = false,
    this.local,
  });

  final String ar;
  final String en;
  final String tr;

  /// The retail price of one unit, in US cents.
  final int cents;
  final DemoUnit unit;
  final DemoKind kind;

  /// The shop's margin on the retail price, in basis points.
  final int marginBp;

  /// False = "cost unknown": the profit reports leave it out and the
  /// coverage figure says so.
  final bool hasCost;

  /// Priced — and bought — in the shop's SECOND currency (dollars in a
  /// pound or lira shop), so the sale and its cost are converted.
  final bool foreign;

  /// How often it sells, against the others.
  final int weight;

  /// The KDV rate of a Turkish demo, in basis points; null = the default.
  final int? taxBp;

  /// WHOLESALE: base units in one carton; null = no package.
  final int? packOf;

  /// The carton has a cost of its own (cheaper than unit × pieces).
  final bool packHasOwnCost;

  /// The retail price in minor units of each demo's own currency, for a
  /// product whose NAME says what it is worth (a top-up of 50 liras); null
  /// = worked out from [cents].
  final ({int ar, int tr, int en})? local;

  String name(String language) => switch (language) {
        'ar' => ar,
        'tr' => tr,
        _ => en,
      };
}

/// The name of the demo shop.
String demoShopName(DemoShopType type, String language) => switch (type) {
      DemoShopType.grocery => switch (language) {
          'ar' => 'بقالة البركة',
          'tr' => 'Bereket Market',
          _ => 'Corner Grocery',
        },
      DemoShopType.cards => switch (language) {
          'ar' => 'مركز النور للاتصالات',
          'tr' => 'Yıldız İletişim',
          _ => 'City Mobile & Cards',
        },
      DemoShopType.wholesale => switch (language) {
          'ar' => 'مستودع الشام للجملة',
          'tr' => 'Anadolu Toptan Gıda',
          _ => 'Northside Wholesale',
        },
    };

/// The line under the shop name on the demo papers.
String demoShopHeader(String language) => switch (language) {
      'ar' => 'شارع السوق الرئيسي',
      'tr' => 'Çarşı Caddesi No: 12',
      _ => '12 Market Street',
    };

String demoShopFooter(String language) => switch (language) {
      'ar' => 'شكراً لزيارتكم',
      'tr' => 'Bizi tercih ettiğiniz için teşekkürler',
      _ => 'Thank you for your visit',
    };

/// The customers of a demo shop: (name, address).
List<(String, String)> demoCustomers(String language) => switch (language) {
      'ar' => const [
          ('أحمد الخطيب', 'حي الميدان'),
          ('محمد العلي', 'شارع بغداد'),
          ('خالد الحسن', 'المزة'),
          ('عمر الشامي', 'باب توما'),
          ('يوسف النجار', 'ركن الدين'),
          ('إبراهيم الحلبي', 'الصالحية'),
          ('محمود درويش', 'كفرسوسة'),
          ('سامر قباني', 'المهاجرين'),
          ('فراس الأحمد', 'برزة'),
          ('باسل العمر', 'جرمانا'),
          ('أم خالد', 'حي الميدان'),
          ('أبو سليم', 'الزاهرة'),
          ('نور الدين حمدان', 'دمر'),
          ('رامي سعيد', 'القصاع'),
          ('وليد الصباغ', 'الشعلان'),
          ('طارق منصور', 'المالكي'),
          ('هاني عبد الله', 'أبو رمانة'),
          ('زياد الخوري', 'باب شرقي'),
          ('ماهر العبد', 'القدم'),
          ('جمال يوسف', 'التضامن'),
          ('سعيد الحموي', 'العباسيين'),
          ('كريم بدران', 'المزرعة'),
          ('عماد الراشد', 'صحنايا'),
          ('نبيل حداد', 'قدسيا'),
        ],
      'tr' => const [
          ('Ahmet Yılmaz', 'Çarşı Mah.'),
          ('Mehmet Kaya', 'Cumhuriyet Cad.'),
          ('Mustafa Demir', 'İstasyon Sok.'),
          ('Ali Şahin', 'Yeni Mah.'),
          ('Hüseyin Çelik', 'Gül Sok.'),
          ('İbrahim Yıldız', 'Atatürk Blv.'),
          ('Hasan Öztürk', 'Bahçelievler'),
          ('Ömer Aydın', 'Fatih Mah.'),
          ('Yusuf Arslan', 'Zafer Cad.'),
          ('Murat Doğan', 'Pazar Yeri'),
          ('Fatma Kılıç', 'Lale Sok.'),
          ('Ayşe Aslan', 'Çınar Mah.'),
          ('Emre Çetin', 'Sanayi Sitesi'),
          ('Burak Koç', 'Okul Sok.'),
          ('Serkan Kurt', 'Barış Mah.'),
          ('Gökhan Özdemir', 'Eski Garaj'),
          ('Işık Bakkal', 'Kale Altı'),
          ('Şükrü Polat', 'Dere Boyu'),
          ('Ümit Güneş', 'İnönü Cad.'),
          ('Çağlar Erdoğan', 'Meydan'),
          ('Selim Aksoy', 'Yıldız Mah.'),
          ('Kemal Taş', 'Sahil Yolu'),
          ('Zeynep Şimşek', 'Çamlık'),
          ('Oğuz Yavuz', 'Kültür Mah.'),
        ],
      _ => const [
          ('Adam Carter', '14 Mill Road'),
          ('Ben Foster', '3 Station Street'),
          ('Chris Morgan', '27 High Street'),
          ('Daniel Reed', '8 Church Lane'),
          ('Ethan Brooks', '51 Park Avenue'),
          ('Frank Hayes', '2 Bridge Street'),
          ('George Palmer', '19 Garden Row'),
          ('Henry Walsh', '6 Market Square'),
          ('Ian Porter', '33 Queen Street'),
          ('Jack Sutton', '11 Elm Close'),
          ('Karen Blake', '40 Mill Road'),
          ('Laura Dean', '7 Kings Road'),
          ('Mark Ellis', '22 Victoria Road'),
          ('Nick Barrett', '5 Orchard Way'),
          ('Oliver Finch', '16 Chapel Street'),
          ('Paul Gibson', '9 West Street'),
          ('Ryan Holt', '28 North Road'),
          ('Sam Jennings', '4 River Walk'),
          ('Tom Lawson', '13 South Parade'),
          ('Victor Nash', '31 Spring Lane'),
          ('Will Osborne', '18 Castle Street'),
          ('Emma Price', '25 Meadow Close'),
          ('Sophie Quinn', '10 Harbour View'),
          ('Leo Reyes', '37 Hill Top'),
        ],
    };

/// A local-looking phone number for demo customer [index].
String demoPhone(String language, int index) {
  final tail = (1000000 + (index * 73121 + 250917) % 9000000).toString();
  return switch (language) {
    'ar' => '09${3 + index % 6}${index % 10}$tail'.substring(0, 10),
    'tr' => '05${3 + index % 3}${index % 10}$tail'.substring(0, 11),
    _ => '555-01${(index % 100).toString().padLeft(2, '0')}',
  };
}

/// The phone country code of the demo shop.
String demoCountryCode(String language) => switch (language) {
      'ar' => '963',
      'tr' => '90',
      _ => '1',
    };

/// The products of a demo shop.
List<DemoProduct> demoProducts(DemoShopType type) => switch (type) {
      DemoShopType.grocery => _grocery,
      DemoShopType.cards => _cards,
      DemoShopType.wholesale => _wholesale,
    };

const List<DemoProduct> _grocery = [
  DemoProduct('سكر', 'Sugar', 'Toz şeker', 110,
      unit: DemoUnit.kg, marginBp: 900, weight: 30, taxBp: 100),
  DemoProduct('رز مصري', 'Rice', 'Pirinç', 160,
      unit: DemoUnit.kg, marginBp: 1200, weight: 24, taxBp: 100),
  DemoProduct('شاي', 'Tea', 'Çay', 260,
      unit: DemoUnit.box, marginBp: 1500, weight: 18, taxBp: 100),
  DemoProduct('قهوة مطحونة', 'Ground coffee', 'Türk kahvesi', 950,
      unit: DemoUnit.kg, marginBp: 1600, weight: 12, taxBp: 1000),
  DemoProduct('طحين', 'Flour', 'Un', 80,
      unit: DemoUnit.kg, marginBp: 1000, weight: 14, taxBp: 100),
  DemoProduct('عدس أحمر', 'Red lentils', 'Kırmızı mercimek', 190,
      unit: DemoUnit.kg, marginBp: 1400, weight: 12, taxBp: 100),
  DemoProduct('برغل', 'Bulgur', 'Bulgur', 120,
      unit: DemoUnit.kg, marginBp: 1400, weight: 10, taxBp: 100),
  DemoProduct('معكرونة', 'Pasta', 'Makarna', 90,
      unit: DemoUnit.bag, marginBp: 1700, weight: 16, taxBp: 100),
  DemoProduct('رب البندورة', 'Tomato paste', 'Salça', 150,
      unit: DemoUnit.box, marginBp: 1800, weight: 12, taxBp: 1000),
  DemoProduct('زيت دوار الشمس', 'Sunflower oil', 'Ayçiçek yağı', 230,
      unit: DemoUnit.liter, marginBp: 1100, weight: 18, taxBp: 100),
  DemoProduct('زيت زيتون', 'Olive oil', 'Zeytinyağı', 680,
      unit: DemoUnit.liter, marginBp: 1500, weight: 8, taxBp: 100),
  DemoProduct('سمنة', 'Ghee', 'Tereyağı', 520,
      unit: DemoUnit.kg, marginBp: 1300, weight: 6, taxBp: 100),
  DemoProduct('ملح', 'Salt', 'Tuz', 40,
      unit: DemoUnit.kg, marginBp: 2500, weight: 8, taxBp: 100),
  DemoProduct('بيض (طبق)', 'Eggs (tray)', 'Yumurta (koli)', 360,
      marginBp: 1000, weight: 20, taxBp: 100),
  DemoProduct('حليب', 'Milk', 'Süt', 120,
      unit: DemoUnit.liter, marginBp: 1200, weight: 20, taxBp: 100),
  DemoProduct('لبن', 'Yogurt', 'Yoğurt', 150,
      unit: DemoUnit.kg, marginBp: 1400, weight: 18, taxBp: 100),
  DemoProduct('جبنة بيضاء', 'White cheese', 'Beyaz peynir', 460,
      unit: DemoUnit.kg, marginBp: 1700, weight: 14, taxBp: 100),
  DemoProduct('لبنة', 'Labneh', 'Labne', 400,
      unit: DemoUnit.kg, marginBp: 1700, weight: 10, taxBp: 100),
  DemoProduct('زيتون أخضر', 'Green olives', 'Yeşil zeytin', 380,
      unit: DemoUnit.kg, marginBp: 2000, weight: 9, taxBp: 100),
  DemoProduct('خبز', 'Bread', 'Ekmek', 50,
      unit: DemoUnit.bag, marginBp: 800, weight: 40, taxBp: 100),
  DemoProduct('بسكويت', 'Biscuits', 'Bisküvi', 60,
      marginBp: 2200, weight: 22, taxBp: 1000),
  DemoProduct('شوكولا', 'Chocolate bar', 'Çikolata', 100,
      marginBp: 2400, weight: 20, taxBp: 1000),
  DemoProduct('شيبس', 'Crisps', 'Cips', 50,
      marginBp: 2500, weight: 24, taxBp: 1000),
  DemoProduct('كولا', 'Cola', 'Kola', 80,
      marginBp: 2000, weight: 26, taxBp: 1000),
  DemoProduct('عصير', 'Fruit juice', 'Meyve suyu', 70,
      marginBp: 2100, weight: 18, taxBp: 1000),
  DemoProduct('مياه معدنية', 'Bottled water', 'Su', 30,
      marginBp: 3000, weight: 30, taxBp: 100),
  DemoProduct('تونة معلبة', 'Canned tuna', 'Ton balığı', 190,
      marginBp: 1600, weight: 10, taxBp: 1000),
  DemoProduct('حمص معلب', 'Canned chickpeas', 'Nohut konservesi', 90,
      marginBp: 1900, weight: 8, taxBp: 1000),
  DemoProduct('مسحوق غسيل', 'Washing powder', 'Çamaşır deterjanı', 330,
      marginBp: 1500, weight: 8),
  DemoProduct('سائل جلي', 'Dish soap', 'Bulaşık deterjanı', 150,
      marginBp: 1900, weight: 9),
  DemoProduct('صابون', 'Soap', 'Sabun', 70, marginBp: 2300, weight: 9),
  DemoProduct('شامبو', 'Shampoo', 'Şampuan', 290, marginBp: 2000, weight: 7),
  DemoProduct('محارم', 'Tissues', 'Peçete', 120, marginBp: 2100, weight: 14),
  DemoProduct('ورق تواليت', 'Toilet paper', 'Tuvalet kâğıdı', 260,
      unit: DemoUnit.bag, marginBp: 1800, weight: 8),
  // Priced in dollars in a pound or lira shop.
  DemoProduct('بطاريات', 'Batteries', 'Pil', 150,
      marginBp: 3000, weight: 5, foreign: true),
  // No cost entered: "cost unknown".
  DemoProduct('ولاعة', 'Lighter', 'Çakmak', 40, hasCost: false, weight: 8),
  DemoProduct('خضار مشكلة', 'Mixed vegetables', 'Karışık sebze', 130,
      unit: DemoUnit.kg, hasCost: false, weight: 14, taxBp: 100),
  DemoProduct('مخلل', 'Pickles', 'Turşu', 210,
      unit: DemoUnit.kg, hasCost: false, weight: 5, taxBp: 1000),
];

const List<DemoProduct> _cards = [
  // The face value is in the name, so the price is given per currency.
  DemoProduct('رصيد موبايل 5000', 'Mobile top-up \$5', 'Kontör 50 TL', 50,
      kind: DemoKind.card,
      marginBp: 700,
      weight: 40,
      local: (ar: 5500, tr: 5300, en: 525)),
  DemoProduct('رصيد موبايل 10000', 'Mobile top-up \$10', 'Kontör 100 TL', 100,
      kind: DemoKind.card,
      marginBp: 650,
      weight: 34,
      local: (ar: 11000, tr: 10500, en: 1050)),
  DemoProduct('رصيد موبايل 25000', 'Mobile top-up \$25', 'Kontör 250 TL', 250,
      kind: DemoKind.card,
      marginBp: 600,
      weight: 14,
      local: (ar: 27000, tr: 26000, en: 2600)),
  DemoProduct('باقة إنترنت 10 غيغا', 'Internet pack 10 GB',
      'İnternet paketi 10 GB', 700,
      kind: DemoKind.card, marginBp: 700, weight: 22),
  DemoProduct('باقة إنترنت 30 غيغا', 'Internet pack 30 GB',
      'İnternet paketi 30 GB', 1500,
      kind: DemoKind.card, marginBp: 650, weight: 16),
  DemoProduct('باقة إنترنت 100 غيغا', 'Internet pack 100 GB',
      'İnternet paketi 100 GB', 3500,
      kind: DemoKind.card, marginBp: 600, weight: 8),
  DemoProduct('بطاقة ألعاب 60', 'Game card 60', 'Oyun kartı 60', 120,
      kind: DemoKind.card, marginBp: 1200, weight: 12),
  DemoProduct('بطاقة ألعاب 325', 'Game card 325', 'Oyun kartı 325', 560,
      kind: DemoKind.card, marginBp: 1000, weight: 8),
  DemoProduct('بطاقة هدايا 10 دولار', 'Gift card \$10', 'Hediye kartı 10 \$',
      1100,
      kind: DemoKind.card, marginBp: 800, weight: 5, foreign: true),
  DemoProduct('شاحن سريع', 'Fast charger', 'Hızlı şarj aleti', 900,
      marginBp: 3200, weight: 6, foreign: true),
  DemoProduct('كبل شحن', 'Charging cable', 'Şarj kablosu', 350,
      marginBp: 4000, weight: 10),
  DemoProduct('سماعات', 'Earphones', 'Kulaklık', 600,
      marginBp: 3500, weight: 7),
  DemoProduct('لاصق حماية', 'Screen protector', 'Ekran koruyucu', 250,
      marginBp: 5000, weight: 9),
  DemoProduct('غطاء هاتف', 'Phone case', 'Telefon kılıfı', 400,
      marginBp: 4500, weight: 8),
  DemoProduct('بطاقة ذاكرة 64 غيغا', 'Memory card 64 GB', 'Hafıza kartı 64 GB',
      800,
      marginBp: 2500, weight: 4, foreign: true),
  // Work, not goods: no cost entered.
  DemoProduct('تفعيل وإعداد هاتف', 'Phone setup', 'Telefon kurulumu', 300,
      kind: DemoKind.service, hasCost: false, weight: 6),
  DemoProduct('تبديل شاشة', 'Screen replacement', 'Ekran değişimi', 2500,
      kind: DemoKind.service, hasCost: false, weight: 2),
];

const List<DemoProduct> _wholesale = [
  DemoProduct('سكر', 'Sugar', 'Toz şeker', 105,
      unit: DemoUnit.kg, marginBp: 700, weight: 26, taxBp: 100, packOf: 50),
  DemoProduct('رز مصري', 'Rice', 'Pirinç', 150,
      unit: DemoUnit.kg, marginBp: 900, weight: 22, taxBp: 100, packOf: 25),
  DemoProduct('طحين', 'Flour', 'Un', 75,
      unit: DemoUnit.kg, marginBp: 800, weight: 16, taxBp: 100, packOf: 50),
  DemoProduct('عدس أحمر', 'Red lentils', 'Kırmızı mercimek', 180,
      unit: DemoUnit.kg, marginBp: 1000, weight: 10, taxBp: 100, packOf: 25),
  DemoProduct('برغل', 'Bulgur', 'Bulgur', 110,
      unit: DemoUnit.kg, marginBp: 1000, weight: 9, taxBp: 100, packOf: 25),
  DemoProduct('شاي', 'Tea', 'Çay', 250,
      unit: DemoUnit.box,
      marginBp: 1100,
      weight: 14,
      taxBp: 100,
      packOf: 24,
      packHasOwnCost: true),
  DemoProduct('قهوة مطحونة', 'Ground coffee', 'Türk kahvesi', 900,
      unit: DemoUnit.kg, marginBp: 1200, weight: 8, taxBp: 1000, packOf: 10),
  DemoProduct('معكرونة', 'Pasta', 'Makarna', 85,
      unit: DemoUnit.bag, marginBp: 1200, weight: 14, taxBp: 100, packOf: 20),
  DemoProduct('رب البندورة', 'Tomato paste', 'Salça', 140,
      unit: DemoUnit.box,
      marginBp: 1300,
      weight: 12,
      taxBp: 1000,
      packOf: 24,
      packHasOwnCost: true),
  DemoProduct('زيت دوار الشمس', 'Sunflower oil', 'Ayçiçek yağı', 220,
      unit: DemoUnit.liter, marginBp: 800, weight: 18, taxBp: 100, packOf: 12),
  DemoProduct('سمنة', 'Ghee', 'Tereyağı', 500,
      unit: DemoUnit.kg, marginBp: 900, weight: 6, taxBp: 100, packOf: 6),
  DemoProduct('ملح', 'Salt', 'Tuz', 35,
      unit: DemoUnit.kg, marginBp: 1800, weight: 6, taxBp: 100, packOf: 24),
  DemoProduct('حليب طويل الأمد', 'Long-life milk', 'Uzun ömürlü süt', 115,
      unit: DemoUnit.liter, marginBp: 900, weight: 12, taxBp: 100, packOf: 12),
  DemoProduct('بسكويت', 'Biscuits', 'Bisküvi', 55,
      marginBp: 1500, weight: 14, taxBp: 1000, packOf: 48),
  DemoProduct('شوكولا', 'Chocolate bar', 'Çikolata', 95,
      marginBp: 1600, weight: 12, taxBp: 1000, packOf: 24),
  DemoProduct('شيبس', 'Crisps', 'Cips', 45,
      marginBp: 1700, weight: 14, taxBp: 1000, packOf: 30),
  DemoProduct('كولا', 'Cola', 'Kola', 75,
      marginBp: 1300,
      weight: 20,
      taxBp: 1000,
      packOf: 24,
      packHasOwnCost: true),
  DemoProduct('عصير', 'Fruit juice', 'Meyve suyu', 65,
      marginBp: 1400, weight: 12, taxBp: 1000, packOf: 27),
  DemoProduct('مياه معدنية', 'Bottled water', 'Su', 28,
      marginBp: 2000, weight: 18, taxBp: 100, packOf: 12),
  DemoProduct('تونة معلبة', 'Canned tuna', 'Ton balığı', 180,
      marginBp: 1100, weight: 8, taxBp: 1000, packOf: 48),
  DemoProduct('مسحوق غسيل', 'Washing powder', 'Çamaşır deterjanı', 320,
      marginBp: 1100, weight: 8, packOf: 6),
  DemoProduct('صابون', 'Soap', 'Sabun', 65,
      marginBp: 1500, weight: 8, packOf: 72),
  DemoProduct('محارم', 'Tissues', 'Peçete', 110,
      marginBp: 1400, weight: 10, packOf: 24),
  // Priced in dollars in a pound or lira shop.
  DemoProduct('بطاريات', 'Batteries', 'Pil', 140,
      marginBp: 2200, weight: 4, foreign: true, packOf: 40),
  // No cost entered: "cost unknown".
  DemoProduct('أكياس نايلون', 'Carrier bags', 'Poşet', 250,
      unit: DemoUnit.kg, hasCost: false, weight: 6),
  DemoProduct('أكواب ورقية', 'Paper cups', 'Karton bardak', 90,
      unit: DemoUnit.bag, hasCost: false, weight: 5, packOf: 20),
];
