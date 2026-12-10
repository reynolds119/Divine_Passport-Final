import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/top_header.dart';

typedef _BankAccount = ({
  String currency,
  String accountType,
  String number,
});

class GiveScreen extends StatelessWidget {
  final VoidCallback? onBack;
  const GiveScreen({super.key, this.onBack});

  static const _bankAccounts = <_BankAccount>[
    (
      currency: 'GHS',
      accountType: 'Cedis Account',
      number: '1441000219801',
    ),
    (
      currency: 'Diaspora',
      accountType: 'Account',
      number: '1441000332251',
    ),
    (
      currency: 'USD',
      accountType: 'Account',
      number: '3441002202920',
    ),
    (
      currency: 'Euro',
      accountType: 'Account',
      number: '3441002202950',
    ),
    (
      currency: 'GBP',
      accountType: 'Account',
      number: '3441002202949',
    ),
  ];

  static const _givingCategories = [
    'Tithes',
    'Offerings',
    'Thanksgiving',
    'Project Support',
    'Missions',
    'Special Donations',
  ];

  Future<void> _copy(BuildContext context, String label, String value) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (context.mounted) {
        toast(context, '$label copied', ToastType.success);
      }
    } catch (e) {
      if (context.mounted) {
        toast(context, 'Could not copy $label: $e', ToastType.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.dp;
    return Column(children: [
      TopHeader(
        caption: 'Divine Passport',
        title: 'Give',
        onBack: onBack,
      ),
      Expanded(
        child: PageBody(children: [
          DPCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Tag('GIVING'),
                const SizedBox(height: 12),
                Text(
                  'Giving fuels our mission',
                  style: TextStyle(
                    color: colors.text,
                    fontFamily: DP.serif,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  'Your generosity supports the work of God and helps '
                  'transform lives.',
                  style: TextStyle(color: colors.muted, height: 1.5),
                ),
              ],
            ),
          ),
          DPCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SectionHeading(
                  icon: Icons.phone_android_rounded,
                  title: 'Mobile Money',
                  subtitle: 'MTN Ghana',
                ),
                const SizedBox(height: 14),
                _CopyableDetail(
                  label: 'Mobile Money number',
                  value: '0544379855',
                  onCopy: () => unawaited(
                    _copy(context, 'Mobile Money number', '0544379855'),
                  ),
                ),
                const Divider(height: 20),
                const _InfoDetail(label: 'Account name', value: 'Enoch Aminu'),
              ],
            ),
          ),
          DPCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SectionHeading(
                  icon: Icons.account_balance_rounded,
                  title: 'Ecobank',
                  subtitle: 'Ecobank Plc',
                ),
                const SizedBox(height: 10),
                const _InfoDetail(
                  label: 'Branch',
                  value: 'Westland Branch, Accra, Ghana',
                ),
                const Divider(height: 24),
                for (var index = 0; index < _bankAccounts.length; index++) ...[
                  _CopyableDetail(
                    label:
                        '${_bankAccounts[index].currency} ${_bankAccounts[index].accountType}',
                    value: _bankAccounts[index].number,
                    onCopy: () => unawaited(
                      _copy(
                        context,
                        '${_bankAccounts[index].currency} account number',
                        _bankAccounts[index].number,
                      ),
                    ),
                  ),
                  if (index != _bankAccounts.length - 1)
                    const Divider(height: 20),
                ],
              ],
            ),
          ),
          DPCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Giving categories',
                  style: TextStyle(
                    color: colors.text,
                    fontFamily: DP.serif,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final category in _givingCategories)
                      _CategoryPill(category),
                  ],
                ),
              ],
            ),
          ),
          DPCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.info_outline_rounded,
                      color: DP.gold, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Paystack checkout and automatic bank verification are '
                      'not available yet. Please give using the details above, '
                      'include your name and giving category as the payment '
                      'reference, and keep your receipt. Payments are not '
                      'confirmed automatically in the app.',
                      style: TextStyle(color: colors.muted, height: 1.5),
                    ),
                  ),
                ]),
                const SizedBox(height: 12),
                Text(
                  'Thank you for partnering with us in advancing God’s Kingdom.',
                  style: TextStyle(
                    color: colors.text,
                    fontFamily: DP.serif,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ]),
      ),
    ]);
  }
}

class _SectionHeading extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _SectionHeading({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.dp;
    return Row(children: [
      Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: colors.surface2,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, color: DP.blue, size: 22),
      ),
      const SizedBox(width: 11),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: colors.text,
                fontFamily: DP.serif,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(subtitle, style: TextStyle(color: colors.muted, fontSize: 12)),
          ],
        ),
      ),
    ]);
  }
}

class _InfoDetail extends StatelessWidget {
  final String label;
  final String value;

  const _InfoDetail({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colors = context.dp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                color: colors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600)),
        const SizedBox(height: 3),
        SelectableText(
          value,
          style: TextStyle(
            color: colors.text,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _CopyableDetail extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onCopy;

  const _CopyableDetail({
    required this.label,
    required this.value,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.dp;
    return Row(children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(
                    color: colors.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            SelectableText(
              value,
              style: TextStyle(
                color: colors.text,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                letterSpacing: .5,
              ),
            ),
          ],
        ),
      ),
      IconButton(
        tooltip: 'Copy $label',
        onPressed: onCopy,
        icon: const Icon(Icons.copy_rounded, color: DP.blue, size: 19),
      ),
    ]);
  }
}

class _CategoryPill extends StatelessWidget {
  final String label;
  const _CategoryPill(this.label);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: context.dp.surface2,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: DP.blue,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
}
