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
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(children: [
        _linha([
          _atalho(context, nome('accountDetails'), 'wallet', EditWalletsPage()),
          _atalho(context, nome('goals'), 'piggy-bank',
              const ObjectivesListPage(backButton: true)),
        ]),
        _linha([
          _atalho(context, nome('subscriptions'), 'subscription',
              const SubscriptionsPage()),
          _atalho(context, nome('loans'), 'loan',
              const CreditDebtTransactions(isCredit: null)),
        ]),
        _lista(context, [
          ('Banco', () => abrir(const TelaBanco())),
          (
            nome('scheduled'),
            () => abrir(
                const UpcomingOverdueTransactions(overdueTransactions: null))
          ),
          (
            navBarIconsData['allSpending']!.labelLong.tr(),
            () => abrir(const WalletDetailsPage(wallet: null))
          ),
          (
            nome('budgetDetails'),
            () => abrir(naBarra
                ? EditBudgetPage()
                : const BudgetsListPage(enableBackButton: true))
          ),
          (nome('categoriesDetails'), () => abrir(EditCategoriesPage())),
          (nome('titlesDetails'), () => abrir(EditAssociatedTitlesPage())),
          if (appStateSettings['showBillSplitterShortcut'] == true)
            ('bill-splitter'.tr(), () => abrir(const BillSplitter())),
          if (notificationsGlobalEnabled)
            (nome('notifications'), () => abrir(const NotificationsPage())),
        ]),
        const SizedBox(height: 10),
        _lista(context, [
          (
            'settings'.tr(),
            () =>
                abrir(SettingsPageFramework(key: settingsPageFrameworkStateKey))
          ),
          (
            'about-app'.tr(namedArgs: {'app': globalAppName}),
            () => abrir(const AboutPage())
          ),
          (
            'feedback'.tr(),
            () => openBottomSheet(context, const RatingPopup(), fullSnap: true)
          ),
          if (appStateSettings['showFAQAndHelpLink'] == true)
            ('faq'.tr(), () => openUrl('https://cashewapp.web.app/faq.html')),
          if (!kIsWeb)
            (
              'Cashew Pro',
              () => abrir(const PremiumPage(popRouteWithPurchase: true))
            ),
        ]),
        const SizedBox(height: 6),
        GoogleAccountLoginButton(key: settingsGoogleAccountLoginButtonKey),
      ]),
    );
  }

  Widget _linha(List<Widget> blocos) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, b) in blocos.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: b),
              ],
            ],
          ),
        ),
      );

  Widget _atalho(
          BuildContext context, String nome, String imagem, Widget tela) =>
      Semantics(
        button: true,
        child: Bloco(
          aoTocar: () => pushRoute(context, tela),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Image.asset('assets/categories/$imagem.png',
                  width: 26, height: 26, excludeFromSemantics: true),
              const SizedBox(height: 18),
              Rotulo(nome, tamanho: 16, forte: true),
            ],
          ),
        ),
      );

  Widget _lista(BuildContext context, List<(String, VoidCallback)> itens) {
    final t = Tons.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(raioBloco),
      child: ColoredBox(
        color: t.sup,
        child: Column(children: [
          for (final (i, (nome, acao)) in itens.indexed) ...[
            if (i > 0)
              Divider(
                  height: 1,
                  thickness: 1,
                  indent: 16,
                  endIndent: 16,
                  color: t.fio),
            Semantics(
              button: true,
              child: Tappable(
                color: t.sup,
                onTap: acao,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 50),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 12, 6),
                    child: Row(children: [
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
          ],
        ]),
      ),
    );
  }
}
