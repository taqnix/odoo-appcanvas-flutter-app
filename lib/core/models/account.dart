import '../json.dart';

class Address {
  const Address({this.id, this.label, this.firstName = '', this.lastName = '', this.company = '', this.address1 = '', this.address2 = '', this.city = '', this.state = '', this.postcode = '', this.country = '', this.phone = '', this.email, this.isDefaultBilling = false, this.isDefaultShipping = false});
  final String? id;
  final String? label;
  final String firstName;
  final String lastName;
  final String company;
  final String address1;
  final String address2;
  final String city;
  final String state;
  final String postcode;
  final String country;
  final String phone;
  final String? email;
  final bool isDefaultBilling;
  final bool isDefaultShipping;
  bool get isEmpty => address1.isEmpty && city.isEmpty && country.isEmpty;
  String get fullName => [firstName, lastName].where((s) => s.isNotEmpty).join(' ');
  String get oneLine => [address1, address2, city, state, postcode, country].where((s) => s.isNotEmpty).join(', ');

  factory Address.fromJson(JsonMap j) => Address(id: strOrNull(j['id']), label: strOrNull(j['label']), firstName: str(j['firstName']), lastName: str(j['lastName']), company: str(j['company']), address1: str(j['address1']), address2: str(j['address2']), city: str(j['city']), state: str(j['state']), postcode: str(j['postcode']), country: str(j['country']), phone: str(j['phone']), email: strOrNull(j['email']), isDefaultBilling: boolOf(j['isDefaultBilling']), isDefaultShipping: boolOf(j['isDefaultShipping']));
  JsonMap toJson() => {if (id != null) 'id': id, if (label != null) 'label': label, 'firstName': firstName, 'lastName': lastName, 'company': company, 'address1': address1, 'address2': address2, 'city': city, 'state': state, 'postcode': postcode, 'country': country, 'phone': phone, if (email != null) 'email': email, 'isDefaultBilling': isDefaultBilling, 'isDefaultShipping': isDefaultShipping};
  Address copyWith({String? id, String? label, String? firstName, String? lastName, String? company, String? address1, String? address2, String? city, String? state, String? postcode, String? country, String? phone, String? email, bool? isDefaultBilling, bool? isDefaultShipping}) => Address(id: id ?? this.id, label: label ?? this.label, firstName: firstName ?? this.firstName, lastName: lastName ?? this.lastName, company: company ?? this.company, address1: address1 ?? this.address1, address2: address2 ?? this.address2, city: city ?? this.city, state: state ?? this.state, postcode: postcode ?? this.postcode, country: country ?? this.country, phone: phone ?? this.phone, email: email ?? this.email, isDefaultBilling: isDefaultBilling ?? this.isDefaultBilling, isDefaultShipping: isDefaultShipping ?? this.isDefaultShipping);
}

class User {
  const User({required this.id, required this.email, this.firstName = '', this.lastName = '', this.displayName = '', this.phone = '', this.avatar, this.role = 'customer', this.ordersCount = 0, this.wishlistCount = 0, this.notificationsUnread = 0});
  final int id;
  final String email;
  final String firstName;
  final String lastName;
  final String displayName;
  final String phone;
  final String? avatar;
  final String role;
  final int ordersCount;
  final int wishlistCount;
  final int notificationsUnread;
  String get name => displayName.isNotEmpty ? displayName : [firstName, lastName].where((s) => s.isNotEmpty).join(' ');
  JsonMap toJson() => {'id': id, 'email': email, 'firstName': firstName, 'lastName': lastName, 'displayName': displayName, 'phone': phone, 'avatar': avatar, 'role': role, 'ordersCount': ordersCount, 'wishlistCount': wishlistCount, 'notificationsUnread': notificationsUnread, 'loggedIn': true};
  User copyWith({String? email, String? firstName, String? lastName, String? displayName, String? phone, int? notificationsUnread}) => User(id: id, email: email ?? this.email, firstName: firstName ?? this.firstName, lastName: lastName ?? this.lastName, displayName: displayName ?? this.displayName, phone: phone ?? this.phone, avatar: avatar, role: role, ordersCount: ordersCount, wishlistCount: wishlistCount, notificationsUnread: notificationsUnread ?? this.notificationsUnread);
  factory User.fromJson(JsonMap j) => User(id: intOf(j['id']), email: str(j['email']), firstName: str(j['firstName']), lastName: str(j['lastName']), displayName: str(j['displayName']), phone: str(j['phone']), avatar: strOrNull(j['avatar']), role: str(j['role'], 'customer'), ordersCount: intOf(j['ordersCount']), wishlistCount: intOf(j['wishlistCount']), notificationsUnread: intOf(j['notificationsUnread']));
}

class AuthTokens {
  const AuthTokens({required this.accessToken, required this.refreshToken, this.expiresIn = 900});
  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  factory AuthTokens.fromJson(JsonMap j) => AuthTokens(accessToken: str(j['accessToken']), refreshToken: str(j['refreshToken']), expiresIn: intOf(j['expiresIn'], 900));
}

class AppNotification {
  const AppNotification({required this.id, this.title = '', this.body = '', this.data = const {}, this.read = false, this.createdAt});
  final int id;
  final String title;
  final String body;
  final JsonMap data;
  final bool read;
  final DateTime? createdAt;
  factory AppNotification.fromJson(JsonMap j) => AppNotification(id: intOf(j['id']), title: str(j['title']), body: str(j['body']), data: asMap(j['data']), read: boolOf(j['read']) || j['readAt'] != null, createdAt: dateOf(j['createdAt'] ?? j['date']));
}
