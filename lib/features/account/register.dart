import '../../engine/contracts.dart';
import 'account_header.dart';
import 'account_stats.dart';
import 'address_book.dart';
import 'auth_form.dart';
import 'notifications_list.dart';
import 'order_tracker.dart';
import 'profile_form.dart';
import 'settings_list.dart';

/// account.header, account.stats, account.orderTracker, auth.form, profile.form, address.book, notifications.list, settings.list
void registerAccountBlocks(NodeRegistry registry) {
  registry
    ..register('account.header', buildAccountHeader)
    ..register('account.stats', buildAccountStats)
    ..register('account.orderTracker', buildOrderTracker)
    ..register('auth.form', buildAuthForm)
    ..register('profile.form', buildProfileForm)
    ..register('address.book', buildAddressBook)
    ..register('notifications.list', buildNotificationsList)
    ..register('settings.list', buildSettingsList);
}
