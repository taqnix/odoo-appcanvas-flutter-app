// The app's own screens (cart, checkout, account, search, filters, sheets, system views…) draw their icons through
// these named icons instead of `Icons.x`, so the release's `theme.iconSet` changes the WHOLE app (docs/ICONS.md rule 3).
//
// A [NamedIcon] = the exact Material glyph the app always used ([material], what the `material` set draws: nothing changes by
// default) + the Fluent glyph the `fluent` set draws. The Fluent glyph is resolved like a designer name: first the Material
// [name] in schema/icon-map.json (so a designed screen and a native screen show the same glyph for the same Material icon),
// then the app's own [fluent] choice for Material icons that the curated map does not cover, then [material] again (brand
// marks such as Apple/Google/TikTok have no Fluent twin).
//
//   const AppIcon(AppIcons.close, size: 18)          // widget
//   Icon(context.appIcon(AppIcons.cart))               // IconData where a widget takes one
import 'package:flutter/material.dart';

import 'icons.dart';
import 'icons.fluent.g.dart';

class NamedIcon {
  const NamedIcon(this.name, this.material, this.fluent);

  /// Material icon name as the designer spells it (looked up in the icon-map, style suffixes ignored).
  final String name;

  /// The glyph of the `material` set.
  final IconData material;

  /// Own Fluent icon (`fluent_<name>`) used when the icon-map has no entry for [name]; null = keep the Material glyph.
  final String? fluent;
}

/// [icon] as drawn by [iconSet] (`material` | `fluent`). [materialToFluent] is a test seam.
IconData resolveNamedIcon(NamedIcon icon, String iconSet, {Map<String, String> materialToFluent = kMaterialToFluent}) {
  if (iconSet != kIconSetFluent) return icon.material;
  return fluentOfMaterial(icon.name, map: materialToFluent) ?? (icon.fluent == null ? null : kFluentIconMap[icon.fluent]) ?? icon.material;
}

extension AppIconsContext on BuildContext {
  /// The [NamedIcon] drawn by the active icon set.
  IconData appIcon(NamedIcon icon) => resolveNamedIcon(icon, iconSetOf(this));
}

/// `Icon` for a [NamedIcon]; same parameters as [Icon].
class AppIcon extends StatelessWidget {
  const AppIcon(this.icon, {super.key, this.size, this.color, this.semanticLabel, this.textDirection});
  final NamedIcon icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;
  final TextDirection? textDirection;

  @override
  Widget build(BuildContext context) => Icon(context.appIcon(icon), size: size, color: color, semanticLabel: semanticLabel, textDirection: textDirection);
}

/// Every icon the app's own screens use (one entry per Material glyph, so the default look is unchanged).
abstract final class AppIcons {
  static const accountBalance = NamedIcon('account_balance', Icons.account_balance, 'fluent_building_bank');
  static const add = NamedIcon('add', Icons.add, 'fluent_add');
  static const addLocationAltOutlined = NamedIcon('add_location_alt_outlined', Icons.add_location_alt_outlined, 'fluent_location_add');
  static const addRounded = NamedIcon('add_rounded', Icons.add_rounded, 'fluent_add');
  static const addShoppingCartRounded = NamedIcon('add_shopping_cart_rounded', Icons.add_shopping_cart_rounded, 'fluent_cart');
  static const animation = NamedIcon('animation', Icons.animation, 'fluent_play_circle');
  static const apple = NamedIcon('apple', Icons.apple, null);
  static const arrowBack = NamedIcon('arrow_back', Icons.arrow_back, 'fluent_arrow_left');
  static const arrowBackIosNew = NamedIcon('arrow_back_ios_new', Icons.arrow_back_ios_new, 'fluent_chevron_left');
  static const blockRounded = NamedIcon('block_rounded', Icons.block_rounded, 'fluent_prohibited');
  static const bookmarkBorder = NamedIcon('bookmark_border', Icons.bookmark_border, 'fluent_bookmark');
  static const brokenImageOutlined = NamedIcon('broken_image_outlined', Icons.broken_image_outlined, 'fluent_image_off');
  static const categoryOutlined = NamedIcon('category_outlined', Icons.category_outlined, 'fluent_grid');
  static const check = NamedIcon('check', Icons.check, 'fluent_checkmark');
  static const checkCircle = NamedIcon('check_circle', Icons.check_circle, 'fluent_checkmark_circle_filled');
  static const checkCircleOutline = NamedIcon('check_circle_outline', Icons.check_circle_outline, 'fluent_checkmark_circle');
  static const checkRounded = NamedIcon('check_rounded', Icons.check_rounded, 'fluent_checkmark');
  static const chevronLeft = NamedIcon('chevron_left', Icons.chevron_left, 'fluent_chevron_left');
  static const chevronRight = NamedIcon('chevron_right', Icons.chevron_right, 'fluent_chevron_right');
  static const circleOutlined = NamedIcon('circle_outlined', Icons.circle_outlined, 'fluent_circle');
  static const close = NamedIcon('close', Icons.close, 'fluent_dismiss');
  static const closeRounded = NamedIcon('close_rounded', Icons.close_rounded, 'fluent_dismiss');
  static const cloudOff = NamedIcon('cloud_off', Icons.cloud_off, 'fluent_cloud_off');
  static const cloudOffRounded = NamedIcon('cloud_off_rounded', Icons.cloud_off_rounded, 'fluent_cloud_off');
  static const confirmationNumber = NamedIcon('confirmation_number', Icons.confirmation_number, 'fluent_ticket_diagonal');
  static const construction = NamedIcon('construction', Icons.construction, 'fluent_wrench');
  static const creditCard = NamedIcon('credit_card', Icons.credit_card, 'fluent_payment');
  static const darkModeOutlined = NamedIcon('dark_mode_outlined', Icons.dark_mode_outlined, 'fluent_weather_moon');
  static const descriptionOutlined = NamedIcon('description_outlined', Icons.description_outlined, 'fluent_document');
  static const deleteForeverOutlined = NamedIcon('delete_forever_outlined', Icons.delete_forever_outlined, 'fluent_delete_dismiss');
  static const deleteOutline = NamedIcon('delete_outline', Icons.delete_outline, 'fluent_delete');
  static const doneAll = NamedIcon('done_all', Icons.done_all, 'fluent_mail_read');
  static const editOutlined = NamedIcon('edit_outlined', Icons.edit_outlined, 'fluent_edit');
  static const errorOutline = NamedIcon('error_outline', Icons.error_outline, 'fluent_error_circle');
  static const errorOutlineRounded = NamedIcon('error_outline_rounded', Icons.error_outline_rounded, 'fluent_error_circle');
  static const expandLess = NamedIcon('expand_less', Icons.expand_less, 'fluent_chevron_up');
  static const expandMore = NamedIcon('expand_more', Icons.expand_more, 'fluent_chevron_down');
  static const favoriteBorderRounded = NamedIcon('favorite_border_rounded', Icons.favorite_border_rounded, 'fluent_heart');
  static const favoriteRounded = NamedIcon('favorite_rounded', Icons.favorite_rounded, 'fluent_heart_filled');
  static const gMobiledata = NamedIcon('g_mobiledata', Icons.g_mobiledata, null);
  static const gppBadOutlined = NamedIcon('gpp_bad_outlined', Icons.gpp_bad_outlined, 'fluent_shield_error');
  static const gridViewRounded = NamedIcon('grid_view_rounded', Icons.grid_view_rounded, 'fluent_grid');
  static const helpOutline = NamedIcon('help_outline', Icons.help_outline, 'fluent_question_circle');
  static const historyRounded = NamedIcon('history_rounded', Icons.history_rounded, 'fluent_history');
  static const imageOutlined = NamedIcon('image_outlined', Icons.image_outlined, 'fluent_image');
  static const infoOutline = NamedIcon('info_outline', Icons.info_outline, 'fluent_info');
  static const iosShareRounded = NamedIcon('ios_share_rounded', Icons.ios_share_rounded, 'fluent_share_ios');
  static const language = NamedIcon('language', Icons.language, 'fluent_globe');
  static const link = NamedIcon('link', Icons.link, 'fluent_link');
  static const localOfferOutlined = NamedIcon('local_offer_outlined', Icons.local_offer_outlined, 'fluent_tag');
  static const localShippingOutlined = NamedIcon('local_shipping_outlined', Icons.local_shipping_outlined, 'fluent_vehicle_truck_profile');
  static const locationOffOutlined = NamedIcon('location_off_outlined', Icons.location_off_outlined, 'fluent_location_off');
  static const locationOnOutlined = NamedIcon('location_on_outlined', Icons.location_on_outlined, 'fluent_location');
  static const lockOutline = NamedIcon('lock_outline', Icons.lock_outline, 'fluent_lock_closed');
  static const menu = NamedIcon('menu', Icons.menu, 'fluent_navigation');
  static const northWestRounded = NamedIcon('north_west_rounded', Icons.north_west_rounded, 'fluent_arrow_up_left');
  static const notificationsActiveOutlined = NamedIcon('notifications_active_outlined', Icons.notifications_active_outlined, 'fluent_alert_on');
  static const notificationsNone = NamedIcon('notifications_none', Icons.notifications_none, 'fluent_alert');
  static const notificationsOutlined = NamedIcon('notifications_outlined', Icons.notifications_outlined, 'fluent_alert');
  static const openInNew = NamedIcon('open_in_new', Icons.open_in_new, 'fluent_open');
  static const openInNewRounded = NamedIcon('open_in_new_rounded', Icons.open_in_new_rounded, 'fluent_open');
  static const payments = NamedIcon('payments', Icons.payments, 'fluent_money');
  static const personOutline = NamedIcon('person_outline', Icons.person_outline, 'fluent_person');
  static const phoneRounded = NamedIcon('phone_rounded', Icons.phone_rounded, 'fluent_call');
  static const placeOutlined = NamedIcon('place_outlined', Icons.place_outlined, 'fluent_location');
  static const playArrow = NamedIcon('play_arrow', Icons.play_arrow, 'fluent_play_filled');
  static const playArrowRounded = NamedIcon('play_arrow_rounded', Icons.play_arrow_rounded, 'fluent_play_filled');
  static const playCircleFillRounded = NamedIcon('play_circle_fill_rounded', Icons.play_circle_fill_rounded, 'fluent_play_circle_filled');
  static const radioButtonChecked = NamedIcon('radio_button_checked', Icons.radio_button_checked, 'fluent_radio_button_filled');
  static const radioButtonUnchecked = NamedIcon('radio_button_unchecked', Icons.radio_button_unchecked, 'fluent_radio_button');
  static const rateReviewOutlined = NamedIcon('rate_review_outlined', Icons.rate_review_outlined, 'fluent_comment_edit');
  static const receiptLongOutlined = NamedIcon('receipt_long_outlined', Icons.receipt_long_outlined, 'fluent_receipt');
  static const refresh = NamedIcon('refresh', Icons.refresh, 'fluent_arrow_clockwise');
  static const remove = NamedIcon('remove', Icons.remove, 'fluent_subtract');
  static const removeRounded = NamedIcon('remove_rounded', Icons.remove_rounded, 'fluent_subtract');
  static const replay = NamedIcon('replay', Icons.replay, 'fluent_arrow_counterclockwise');
  static const schedule = NamedIcon('schedule', Icons.schedule, 'fluent_clock');
  static const search = NamedIcon('search', Icons.search, 'fluent_search');
  static const searchOffRounded = NamedIcon('search_off_rounded', Icons.search_off_rounded, 'fluent_search');
  static const searchRounded = NamedIcon('search_rounded', Icons.search_rounded, 'fluent_search');
  static const shoppingBagOutlined = NamedIcon('shopping_bag_outlined', Icons.shopping_bag_outlined, 'fluent_shopping_bag');
  static const slideshow = NamedIcon('slideshow', Icons.slideshow, 'fluent_slide_play');
  static const snapchat = NamedIcon('snapchat', Icons.snapchat, null);
  static const star = NamedIcon('star', Icons.star, 'fluent_star_filled');
  static const starBorderRounded = NamedIcon('star_border_rounded', Icons.star_border_rounded, 'fluent_star');
  static const starHalfRounded = NamedIcon('star_half_rounded', Icons.star_half_rounded, 'fluent_star_half');
  static const starOutline = NamedIcon('star_outline', Icons.star_outline, 'fluent_star');
  static const starOutlineRounded = NamedIcon('star_outline_rounded', Icons.star_outline_rounded, 'fluent_star');
  static const starRounded = NamedIcon('star_rounded', Icons.star_rounded, 'fluent_star_filled');
  static const swapVertRounded = NamedIcon('swap_vert_rounded', Icons.swap_vert_rounded, 'fluent_arrow_sort');
  static const systemUpdate = NamedIcon('system_update', Icons.system_update, 'fluent_phone_update');
  static const telegram = NamedIcon('telegram', Icons.telegram, null);
  static const tiktok = NamedIcon('tiktok', Icons.tiktok, null);
  static const tuneRounded = NamedIcon('tune_rounded', Icons.tune_rounded, 'fluent_options');
  static const verifiedRounded = NamedIcon('verified_rounded', Icons.verified_rounded, 'fluent_checkmark_starburst_filled');
  static const viewListRounded = NamedIcon('view_list_rounded', Icons.view_list_rounded, 'fluent_list');
  static const visibility = NamedIcon('visibility', Icons.visibility, 'fluent_eye');
  static const visibilityOffOutlined = NamedIcon('visibility_off_outlined', Icons.visibility_off_outlined, 'fluent_eye_off');
  static const visibilityOutlined = NamedIcon('visibility_outlined', Icons.visibility_outlined, 'fluent_eye');
  static const warningAmberRounded = NamedIcon('warning_amber_rounded', Icons.warning_amber_rounded, 'fluent_warning');
  static const wifiOff = NamedIcon('wifi_off', Icons.wifi_off, 'fluent_wifi_off');
  static const zoomOutMapRounded = NamedIcon('zoom_out_map_rounded', Icons.zoom_out_map_rounded, 'fluent_full_screen_maximize');

  /// All entries (tests check that each resolves in both sets).
  static const List<NamedIcon> all = [accountBalance, add, addLocationAltOutlined, addRounded, addShoppingCartRounded, animation, apple, arrowBack, arrowBackIosNew, blockRounded, bookmarkBorder, brokenImageOutlined, categoryOutlined, check, checkCircle, checkCircleOutline, checkRounded, chevronLeft, chevronRight, circleOutlined, close, closeRounded, cloudOff, cloudOffRounded, confirmationNumber, construction, creditCard, darkModeOutlined, deleteForeverOutlined, deleteOutline, descriptionOutlined, doneAll, editOutlined, errorOutline, errorOutlineRounded, expandLess, expandMore, favoriteBorderRounded, favoriteRounded, gMobiledata, gppBadOutlined, gridViewRounded, helpOutline, historyRounded, imageOutlined, infoOutline, iosShareRounded, language, link, localOfferOutlined, localShippingOutlined, locationOffOutlined, locationOnOutlined, lockOutline, menu, northWestRounded, notificationsActiveOutlined, notificationsNone, notificationsOutlined, openInNew, openInNewRounded, payments, personOutline, phoneRounded, placeOutlined, playArrow, playArrowRounded, playCircleFillRounded, radioButtonChecked, radioButtonUnchecked, rateReviewOutlined, receiptLongOutlined, refresh, remove, removeRounded, replay, schedule, search, searchOffRounded, searchRounded, shoppingBagOutlined, slideshow, snapchat, star, starBorderRounded, starHalfRounded, starOutline, starOutlineRounded, starRounded, swapVertRounded, systemUpdate, telegram, tiktok, tuneRounded, verifiedRounded, viewListRounded, visibility, visibilityOffOutlined, visibilityOutlined, warningAmberRounded, wifiOff, zoomOutMapRounded];
}
