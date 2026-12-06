import '../json.dart';
import 'common.dart';
import 'account.dart';

class OrderItem {
  const OrderItem({required this.id, this.productId = 0, required this.name, this.qty = 1, this.image, this.total = Amount.zero, this.attributes = const []});
  final int id;
  final int productId;
  final String name;
  final int qty;
  final Img? image;
  final Amount total;
  final List<MapEntry<String, String>> attributes;
  factory OrderItem.fromJson(JsonMap j) => OrderItem(id: intOf(j['id']), productId: intOf(j['productId']), name: str(j['name']), qty: intOf(j['qty'], 1), image: Img.fromJsonOrNull(j['image']), total: Amount(intOf(j['total']), str(j['formatted'] is Map ? asMap(j['formatted'])['total'] : j['formatted'])), attributes: [for (final a in asMapList(j['attributes'])) MapEntry(str(a['name']), str(a['value']))]);
}

class OrderEvent {
  const OrderEvent({required this.status, this.label = '', this.date, this.note = ''});
  final String status;
  final String label;
  final DateTime? date;
  final String note;
}

class Tracking {
  const Tracking({this.provider = '', this.number = '', this.url});
  final String provider;
  final String number;
  final String? url;
}

class Order {
  const Order({required this.id, this.number = '', this.status = '', this.statusLabel = '', this.date, this.total = 0, this.formatted = const {}, this.items = const [], this.billing = const Address(), this.shipping = const Address(), this.paymentMethodTitle = '', this.shippingMethods = const [], this.customerNote = '', this.timeline = const [], this.tracking = const [], this.canCancel = false, this.canReorder = false, this.canPay = false, this.payUrl, this.raw = const {}});
  final int id;
  final String number;
  /// Status key (one of the seven: pending, processing, on-hold, completed, cancelled, refunded, failed)
  final String status;
  final String statusLabel;
  final DateTime? date;
  final int total;
  /// total, subtotal, shipping, tax, discount
  final Map<String, String> formatted;
  final List<OrderItem> items;
  final Address billing;
  final Address shipping;
  final String paymentMethodTitle;
  final List<String> shippingMethods;
  final String customerNote;
  final List<OrderEvent> timeline;
  final List<Tracking> tracking;
  final bool canCancel;
  final bool canReorder;
  final bool canPay;
  /// single-use pay-bridge URL for unpaid orders (open in a WebView)
  final String? payUrl;
  final JsonMap raw;
  String f(String key) => formatted[key] ?? '';
  factory Order.fromJson(JsonMap j) {
    final pm = asMap(j['paymentMethod']);
    return Order(
      id: intOf(j['id']), number: str(j['number'], str(j['id'])), status: str(j['status']), statusLabel: str(j['statusLabel']), date: dateOf(j['date']), total: intOf(j['total']), formatted: strMap(j['formatted']),
      items: [for (final i in asMapList(j['items'])) OrderItem.fromJson(i)], billing: Address.fromJson(asMap(j['billing'])), shipping: Address.fromJson(asMap(j['shipping'])), paymentMethodTitle: str(pm['title']),
      shippingMethods: [for (final s in asList<Object?>(j['shippingMethods'])) s is Map ? str(s['title']) : str(s)], customerNote: str(j['customerNote']),
      timeline: [for (final t in asMapList(j['timeline'])) OrderEvent(status: str(t['status']), label: str(t['label']), date: dateOf(t['date']), note: str(t['note']))],
      tracking: [for (final t in asMapList(j['tracking'])) Tracking(provider: str(t['provider']), number: str(t['number']), url: strOrNull(t['url']))],
      canCancel: boolOf(j['canCancel']), canReorder: boolOf(j['canReorder']), canPay: boolOf(j['canPay']), payUrl: strOrNull(j['payUrl']), raw: j,
    );
  }
}
