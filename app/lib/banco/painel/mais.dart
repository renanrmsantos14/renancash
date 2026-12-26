/// Mais: o que se usa toda semana em blocos, o resto em lista.
library;

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/tela.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/aboutPage.dart';
import 'package:budget/pages/billSplitter.dart';
import 'package:budget/pages/budgetsListPage.dart';
import 'package:budget/pages/creditDebtTransactionsPage.dart';
import 'package:budget/pages/editAssociatedTitlesPage.dart';
import 'package:budget/pages/editBudgetPage.dart';
import 'package:budget/pages/editCategoriesPage.dart';
import 'package:budget/pages/editWalletsPage.dart';
import 'package:budget/pages/notificationsPage.dart';
import 'package:budget/pages/objectivesListPage.dart';
import 'package:budget/pages/premiumPage.dart';
import 'package:budget/pages/settingsPage.dart';
import 'package:budget/pages/subscriptionsPage.dart';
import 'package:budget/pages/upcomingOverdueTransactionsPage.dart';
import 'package:budget/pages/walletDetailsPage.dart';
import 'package:budget/struct/languageMap.dart';
import 'package:budget/struct/navBarIconsData.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/accountAndBackup.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/notificationsSettings.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/ratingPopup.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

class PainelMais extends StatelessWidget {
  const PainelMais({super.key});

  @override
  Widget build(BuildContext context) {
    String nome(String chave) => navBarIconsData[chave]!.label.tr();
    final naBarra = [0, 1, 2]
        .any((i) => appStateSettings['customNavBarShortcut$i'] == 'budgets');
    void abrir(Widget tela) => pushRoute(context, tela);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: margem),
      child: Column(children: [
        LinhaBlocos([
          _atalho(
              context,
              nome('accountDetails'),
              icone(Icons.account_balance_wallet_outlined,
                  Icons.account_balance_wallet_rounded),
              EditWalletsPage()),
          _atalho(
              context,
              nome('goals'),
              icone(Icons.savings_outlined, Icons.savings_rounded),
              const ObjectivesListPage(backButton: true)),
        ]),
        LinhaBlocos([
          _atalho(
              context,
              nome('subscriptions'),
              icone(Icons.autorenew_outlined, Icons.autorenew_rounded),
              const SubscriptionsPage()),
          _atalho(
              context,
              nome('loans'),
              icone(Icons.handshake_outlined, Icons.handshake_rounded),
              const CreditDebtTransactions(isCredit: null)),
        ]),
        _lista(context, [
          (
            'Banco',
            icone(
                Icons.account_balance_outlined, Icons.account_balance_rounded),
            () => abrir(const TelaBanco())
          ),
          (
            nome('scheduled'),
            icone(Icons.event_outlined, Icons.event_rounded),
            () => abrir(
                const UpcomingOverdueTransactions(overdueTransactions: null))
          ),
          (
            navBarIconsData['allSpending']!.labelLong.tr(),
            icone(Icons.show_chart_outlined, Icons.show_chart_rounded),
            () => abrir(const WalletDetailsPage(wallet: null))
          ),
          (
            nome('budgetDetails'),
            icone(Icons.donut_small_outlined, Icons.donut_small_rounded),
            () => abrir(naBarra
                ? EditBudgetPage()
                : const BudgetsListPage(enableBackButton: true))
          ),
          (
            nome('categoriesDetails'),
            icone(Icons.category_outlined, Icons.category_rounded),
            () => abrir(EditCategoriesPage())
          ),
          (
            nome('titlesDetails'),
            icone(Icons.title_outlined, Icons.title_rounded),
            () => abrir(EditAssociatedTitlesPage())
          ),
          if (appStateSettings['showBillSplitterShortcut'] == true)
            (
              'bill-splitter'.tr(),
              icone(Icons.call_split_outlined, Icons.call_split_rounded),
              () => abrir(const BillSplitter())
            ),
          if (notificationsGlobalEnabled)
            (
              nome('notifications'),
              icone(Icons.notifications_outlined, Icons.notifications_rounded),
              () => abrir(const NotificationsPage())
            ),
        ]),
        const SizedBox(height: 10),
        _lista(context, [
          (
            'settings'.tr(),
            icone(Icons.settings_outlined, Icons.settings_rounded),
            () =>
                abrir(SettingsPageFramework(key: settingsPageFrameworkStateKey))
          ),
          (
            'about-app'.tr(namedArgs: {'app': globalAppName}),
            icone(Icons.info_outlined, Icons.info_rounded),
            () => abrir(const AboutPage())
          ),
          (
            'feedback'.tr(),
            icone(Icons.rate_review_outlined, Icons.rate_review_rounded),
            () => openBottomSheet(context, const RatingPopup(), fullSnap: true)
          ),
          if (appStateSettings['showFAQAndHelpLink'] == true)
            (
              'faq'.tr(),
              icone(Icons.help_outlined, Icons.help_rounded),
              () => openUrl('https://cashewapp.web.app/faq.html')
            ),
          if (!kIsWeb)
            (
              'Cashew Pro',
              icone(Icons.star_outlined, Icons.star_rounded),
              () => abrir(const PremiumPage(popRouteWithPurchase: true))
            ),
        ]),
        const SizedBox(height: 6),
        // Com a barra lateral o botão já está nela, e esta chave não se repete.
        if (!getIsFullScreen(context))
          GoogleAccountLoginButton(key: settingsGoogleAccountLoginButtonKey),
      ]),
    );
  }

  Widget _atalho(
          BuildContext context, String nome, IconData desenho, Widget tela) =>
      Semantics(
        button: true,
        child: Bloco(
          aoTocar: () => pushRoute(context, tela),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(desenho, size: 26, color: Tons.of(context).texto),
              const SizedBox(height: 22),
              Rotulo(nome, tamanho: 16, forte: true),
            ],
          ),
        ),
      );

  Widget _lista(
      BuildContext context, List<(String, IconData, VoidCallback)> itens) {
    final t = Tons.of(context);
    return BlocoLista([
      for (final (nome, desenho, acao) in itens)
        Semantics(
          button: true,
          child: Tappable(
            color: Colors.transparent,
            onTap: acao,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 54),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(4, 6, 0, 6),
                child: Row(children: [
                  Icon(desenho, size: 22, color: t.fraco),
                  const SizedBox(width: 14),
                  Expanded(child: Letra(nome, linhas: 2)),
                  Icon(
                      icone(Icons.chevron_right_outlined,
                          Icons.chevron_right_rounded),
                      size: 22,
                      color: t.fraco),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}
