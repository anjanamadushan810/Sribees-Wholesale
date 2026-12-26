import 'format.dart';

typedef Json = Map<String, dynamic>;

DateTime? _date(Object? value) =>
    value == null ? null : DateTime.parse(value as String);

List<T> _list<T>(Object? value, T Function(Json) parse) => [
  for (final item in value as List) parse(item as Json),
];

class User {
  User.fromJson(this.json)
    : id = json['id'] as String,
      username = json['username'] as String,
      isAdmin = json['role'] == 'admin',
      shopName = json['shop_name'] as String;

  final Json json;
  final String id, username, shopName;
  final bool isAdmin;
}

class Shop {
  Shop.fromJson(Json json)
    : id = json['id'] as String,
      username = json['username'] as String,
      shopName = json['shop_name'] as String,
      ownerName = json['owner_name'] as String,
      phone = json['phone'] as String,
      address = json['address'] as String,
      isActive = json['is_active'] as bool,
      balance = parseMoney(json['balance'] as String);

  final String id, username, shopName, ownerName, phone, address;
  final bool isActive;
  final int balance;
}

class Product {
  Product.fromJson(this.json)
    : id = json['id'] as String,
      name = json['name'] as String,
      sizeValue = json['size_value']?.toString(),
      sizeUnit = json['size_unit'] as String?,
      sizeText = json['size_text'] as String,
      photoUrl = json['photo_url'] as String?,
      shopPrice = parseMoney(json['shop_price'] as String),
      mrp = parseMoney(json['mrp'] as String),
      stock = json['stock_qty'] as int,
      isActive = json['is_active'] as bool,
      isOnline = json['is_online'] as bool? ?? false;

  final Json json;
  final String id, name, sizeText;

  /// Null when the name already says the size.
  final String? sizeValue, sizeUnit;
  final String? photoUrl;
  final int shopPrice, mrp, stock;
  final bool isActive;

  /// Name, photo, price and stock come from Sribees Online by themselves.
  final bool isOnline;

  /// Nearly sold out.
  bool get isLow => stock <= 10;

  Product copyWith({int? stock, String? shopPrice}) => Product.fromJson({
    ...json,
    'stock_qty': ?stock,
    'shop_price': ?shopPrice,
  });
}

class OrderItem {
  OrderItem.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      sizeText = json['size_text'] as String,
      unitPrice = parseMoney(json['unit_price'] as String),
      ordered = json['qty_ordered'] as int,
      delivered = json['qty_delivered'] as int?;

  final String id, name, sizeText;
  final int unitPrice, ordered;
  final int? delivered;

  int get total => unitPrice * (delivered ?? ordered);
}

class Order {
  Order.fromJson(Json json)
    : id = json['id'] as String,
      number = 'O-${json['order_no']}',
      shopName = json['shop_name'] as String,
      status = json['status'] as String,
      note = json['note'] as String,
      total = parseMoney(json['total'] as String),
      createdAt = _date(json['created_at'])!,
      deliveredAt = _date(json['delivered_at']),
      cancelledAt = _date(json['cancelled_at']),
      billId = (json['bill'] as Json?)?['id'] as String?,
      items = _list(json['items'], OrderItem.fromJson);

  final String id, number, shopName, status, note;
  final int total;
  final DateTime createdAt;
  final DateTime? deliveredAt, cancelledAt;
  final String? billId;
  final List<OrderItem> items;
}

class BillPayment {
  BillPayment.fromJson(Json json)
    : paidAt = _date(json['paid_at'])!,
      amount = parseMoney(json['amount'] as String);

  final DateTime paidAt;
  final int amount;
}

class Bill {
  Bill.fromJson(Json json)
    : id = json['id'] as String,
      number = 'B-${json['bill_no']}',
      isOldDebt = json['kind'] == 'opening',
      shopName = json['shop_name'] as String,
      status = json['status'] as String,
      issuedAt = _date(json['issued_at'])!,
      total = parseMoney(json['total'] as String),
      paid = parseMoney(json['paid'] as String),
      due = parseMoney(json['due'] as String),
      items = _list(json['items'] ?? const [], OrderItem.fromJson),
      payments = _list(json['payments'] ?? const [], BillPayment.fromJson);

  final String id, number, shopName, status;
  final bool isOldDebt;
  final DateTime issuedAt;
  final int total, paid, due;
  final List<OrderItem> items;
  final List<BillPayment> payments;
}

/// One line of a shop's account: a bill or a payment.
class AccountEntry {
  AccountEntry.fromJson(Json json)
    : isBill = json['type'] == 'bill',
      id = json['id'] as String,
      isOldDebt = json['kind'] == 'opening',
      at = _date(json['at'])!,
      amount = parseMoney(json['amount'] as String),
      billNumber = 'B-${json['bill_no']}',
      note = json['note'] as String,
      isVoided = json['voided_at'] != null,
      voidReason = json['void_reason'] as String? ?? '';

  final bool isBill, isOldDebt, isVoided;
  final String id, billNumber, note, voidReason;
  final DateTime at;
  final int amount;
}
