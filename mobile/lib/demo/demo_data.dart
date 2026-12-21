import '../core/models.dart';
import 'demo_server.dart';

/// Example logins, shown on the login screen of a demo build.
const demoLogins = [
  (role: 'Admin', username: 'admin', password: 'admin123'),
  (role: 'Shop', username: 'nimal', password: 'nimal123'),
  (role: 'Shop', username: 'kamal', password: 'kamal123'),
];

const _products = [
  ('සබන් Soap', '100', 'g', '120.00', '150.00', 200),
  ('රෙදි සෝදන කුඩු Washing Powder', '1', 'kg', '480.00', '560.00', 60),
  ('කිරිපිටි Milk Powder', '400', 'g', '1050.00', '1150.00', 80),
  ('තේ කොළ Tea', '200', 'g', '390.00', '450.00', 120),
  ('පොල් තෙල් Coconut Oil', '1', 'l', '820.00', '950.00', 40),
  ('බිස්කට් Biscuits', '80', 'g', '85.00', '100.00', 300),
  ('නූඩ්ල්ස් Noodles', '75', 'g', '105.00', '130.00', 5),
  ('දන්තාලේප Toothpaste', '120', 'g', '230.00', '280.00', 90),
  ('ෂැම්පු Shampoo', '180', 'ml', '520.00', '620.00', 35),
  ('තක්කාලි සෝස් Tomato Sauce', '400', 'g', '410.00', '480.00', 0),
];

/// A little history, made through the same rules as everything else.
void fillWithExamples(DemoServer server) {
  final [adminLogin, nimalLogin, kamalLogin] = demoLogins;
  final adminUser = server.addUser({
    'username': adminLogin.username,
    'password': adminLogin.password,
    'role': 'admin',
  });
  final admin = adminUser['id'] as String;

  Json send(String user, String method, String path, [Json body = const {}]) =>
      server.call(method, path, userId: user, body: body)! as Json;

  server.timeShift = const Duration(days: 20);
  final nimal =
      send(admin, 'POST', '/shops', {
            'username': nimalLogin.username,
            'password': nimalLogin.password,
            'shop_name': 'නිමල් ස්ටෝර්ස්',
            'owner_name': 'නිමල්',
            'phone': '070 000 0001',
            'address': 'ගම්පහ',
          })['id']
          as String;
  final kamal =
      send(admin, 'POST', '/shops', {
            'username': kamalLogin.username,
            'password': kamalLogin.password,
            'shop_name': 'Kamal Traders',
            'owner_name': 'Kamal',
            'phone': '070 000 0002',
            'address': 'Kandy',
            'opening_balance': '15000.00',
          })['id']
          as String;
  final products = [
    for (final (name, size, unit, price, mrp, stock) in _products)
      send(admin, 'POST', '/products', {
        'name': name,
        'size_value': size,
        'size_unit': unit,
        'shop_price': price,
        'mrp': mrp,
        'stock_qty': stock,
      }),
  ];

  var request = 0;
  Json order(String shop, Map<int, int> quantities) =>
      send(shop, 'POST', '/orders', {
        'client_request_id': 'example-${request++}',
        'items': [
          for (final MapEntry(key: index, value: qty) in quantities.entries)
            {
              'product_id': products[index]['id'],
              'qty': qty,
              'shop_price': products[index]['shop_price'],
            },
        ],
      });

  void deliver(Json order, String payment) =>
      send(admin, 'POST', '/orders/${order['id']}/deliver', {
        'payment': payment,
        'items': [
          for (final item in (order['items'] as List).cast<Json>())
            {'item_id': item['id'], 'qty': item['qty_ordered']},
        ],
      });

  server.timeShift = const Duration(days: 14);
  deliver(order(nimal, {0: 50, 2: 10}), 'none');
  server.timeShift = const Duration(days: 9);
  deliver(order(nimal, {3: 20, 5: 40}), 'none');
  deliver(order(kamal, {1: 5, 7: 10}), 'full');
  server.timeShift = const Duration(days: 5);
  send(admin, 'POST', '/shops/$nimal/payments', {
    'client_request_id': 'example-${request++}',
    'amount': '20000.00',
  });
  server.timeShift = const Duration(hours: 3);
  order(nimal, {0: 12, 4: 6});
  server.timeShift = const Duration(hours: 1);
  order(kamal, {5: 24, 8: 4});
  server.timeShift = Duration.zero;
}
