import 'dart:convert';

import 'package:burkibuy/features/payments/mobile_money.dart';
import 'package:burkibuy/features/shops/admin/payouts_admin.dart';
import 'package:burkibuy/features/shops/seller_money.dart';
import 'package:burkibuy/features/shops/shops.dart';

/// Exemples communs aux tests de l'argent des vendeurs, au format renvoyé par la base.

String inHours(int h, [int m = 0]) =>
    DateTime.now().add(Duration(hours: h, minutes: m, seconds: 30)).toUtc().toIso8601String();

final onePixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

const accounts = [
  {'method': 'orange_money', 'phone': '+22670000001', 'holder': 'Ouédraogo Awa'},
];

Map<String, dynamic> payoutJson({String status = 'requested', Map<String, dynamic> extra = const {}}) => {
  'id': 'p1',
  'number': 'VR-000001',
  'amount_fcfa': 42850,
  'method': 'orange_money',
  'phone': '+22670000001',
  'holder': 'Ouédraogo Awa',
  'status': status,
  'requested_at': inHours(-1),
  'due_at': inHours(23, 46),
  'can_cancel': status == 'requested',
  ...extra,
};

SellerMoney money({
  int available = 42850,
  int pending = 23800,
  int debt = 0,
  bool identityNeeded = false,
  Map<String, dynamic>? payout,
  Map<String, dynamic>? settlement,
  bool blocked = false,
  bool withAccounts = true,
}) => SellerMoney.fromJson({
  'available_fcfa': available,
  'pending_fcfa': pending,
  'debt_fcfa': debt,
  'paid_fcfa': 31500,
  'debt_limit_fcfa': 10000,
  'debt_warning': debt >= 8000,
  'blocked': blocked,
  'auto_reopen': true,
  'min_amount_fcfa': 5000,
  'delay_hours': 24,
  'return_days': 7,
  'commission_rate': 5.00,
  'identity_needed': identityNeeded,
  'accounts': withAccounts ? accounts : const <dynamic>[],
  'payout': payout,
  'settlement': settlement,
  'debt_reason': {'cash_fcfa': debt == 0 ? 0 : debt * 20, 'commission_fcfa': debt, 'other_fcfa': 0},
  'month': {
    'from': '2026-12-01',
    'sales_fcfa': 87000,
    'delivery_fcfa': 3000,
    'commission_fcfa': 4350,
    'earnings_fcfa': 85650,
  },
  'movements': [
    {
      'kind': 'order',
      'amount_fcfa': 23800,
      'order_number': 'BB-000126-1',
      'created_at': '2026-12-25T10:00:00Z',
      'available_at': '2027-01-01T10:00:00Z',
    },
    {
      'kind': 'order',
      'amount_fcfa': -900,
      'cash_fcfa': 19000,
      'order_number': 'BB-000123-2',
      'created_at': '2026-12-24T10:00:00Z',
    },
    {'kind': 'order', 'amount_fcfa': 24750, 'order_number': 'BB-000112', 'created_at': '2026-12-17T16:20:00Z'},
    {
      'kind': 'payout',
      'amount_fcfa': -31500,
      'payout_method': 'orange_money',
      'payout_status': 'paid',
      'payout_number': 'VR-000003',
      'created_at': '2026-12-16T11:05:00Z',
    },
  ],
});

final pastPayouts = [
  SellerPayout.fromJson(payoutJson()),
  SellerPayout.fromJson(
    payoutJson(
      status: 'paid',
      extra: {'id': 'p0', 'amount_fcfa': 31500, 'decided_at': '2026-12-18T10:42:00Z', 'reference': 'CI261218.1042'},
    ),
  ),
  SellerPayout.fromJson(
    payoutJson(
      status: 'refused',
      extra: {'id': 'p9', 'amount_fcfa': 8000, 'decided_at': '2026-12-08T09:00:00Z', 'reason': 'numéro à un autre nom'},
    ),
  ),
];

MyShop shop({bool blocked = false}) => MyShop.fromJson({
  'id': 's1',
  'name': 'Awa Mode',
  'seller_type': 'individual',
  'city': 'Bobo-Dioulasso',
  'status': blocked ? 'suspended' : 'open',
  'suspended_reason': blocked ? 'Somme due à BurkiBuy' : null,
  'debt_blocked': blocked,
  'verified': true,
  'created_at': '2026-12-20T10:15:00Z',
});

const methods = [
  MobileMoneyMethod(code: 'orange_money', enabled: true, number: '+22665258201', holder: 'BurkiBuy'),
  MobileMoneyMethod(code: 'moov_money', enabled: true, number: '+22653826161', holder: 'BurkiBuy'),
];

final adminPayouts = AdminPayouts.fromJson({
  'counts': {'requested': 2, 'paid': 9, 'refused': 1, 'cancelled': 3},
  'due_fcfa': 82850,
  'delay_hours': 24,
  'debt_limit_fcfa': 10000,
  'items': [
    {
      ...payoutJson(extra: {'id': 'p2', 'amount_fcfa': 40000, 'method': 'moov_money', 'due_at': inHours(2, 10)}),
      'shop': {'id': 's2', 'name': 'Sanou Déco', 'city': 'Koudougou'},
    },
    {
      ...payoutJson(),
      'shop': {'id': 's1', 'name': 'Awa Mode', 'city': 'Bobo-Dioulasso'},
    },
  ],
  'debtors': [
    {'id': 's3', 'name': 'Shop Tech', 'city': 'Ouagadougou', 'debt_fcfa': 12000, 'blocked': true, 'warned': true},
    {'id': 's4', 'name': 'Faso Électro', 'city': 'Ouagadougou', 'debt_fcfa': 9500, 'blocked': false, 'warned': true},
  ],
  'settlements': [
    {
      'id': 'r1',
      'shop': {'id': 's3', 'name': 'Shop Tech'},
      'method': 'orange_money',
      'amount_fcfa': 12000,
      'image_path': 's3/a.jpg',
      'created_at': inHours(-1),
    },
  ],
});

AdminPayout adminPayout({String status = 'requested', bool own = false}) => AdminPayout.fromJson({
  ...payoutJson(
    status: status,
    extra: status == 'paid'
        ? {'decided_at': '2026-12-25T18:00:00Z', 'reference': 'CI261225.1540', 'proof_path': 's1/x.jpg'}
        : const {},
  ),
  'shop': {'id': 's1', 'name': 'Awa Mode', 'city': 'Bobo-Dioulasso'},
  'lines': [
    {'kind': 'order', 'order_number': 'BB-000112', 'amount_fcfa': 24750, 'cash': false},
    {'kind': 'order', 'order_number': 'BB-000109-1', 'amount_fcfa': 19000, 'cash': false},
    {'kind': 'order', 'order_number': 'BB-000123-2', 'amount_fcfa': -900, 'cash': true},
  ],
  'carried_fcfa': 0,
  'left_fcfa': 0,
  'own_shop': own,
  'can_verify': true,
  'identity': [
    {'id': 'd1', 'kind': 'id_front'},
    {'id': 'd2', 'kind': 'id_back'},
  ],
  'decided_by': status == 'paid' ? 'Koura Toussaint' : '',
});
