/// Lançar e editar em tela estreita: liga as peças de `editar.dart` ao estado
/// da página do Cashew. Gravar, descartar e validar continuam na página.
part of 'package:budget/pages/addTransactionPage.dart';

extension EditarNoPainel on _AddTransactionPageState {
  // ignore: invalid_use_of_protected_member
  void _refazer(VoidCallback muda) => setState(muda);

  Future<void> voltar() async {
    if (widget.transaction != null) {
      discardChangesPopup(
        context,
        previousObject: await addDefaultMissingValues(widget.transaction!),
        currentObject: await createTransaction(),
      );
    } else {
      showDiscardChangesPopupIfNotEditing();
    }
  }

  Future<void> escolherCategoria() => selectCategorySequence(
        context,
        selectedCategory: selectedCategory,
        setSelectedCategory: setSelectedCategory,
        selectedSubCategory: selectedSubCategory,
        setSelectedSubCategory: setSelectedSubCategory,
        skipIfSet: false,
        selectedIncomeInitial: selectedIncome,
      );

  /// Antes de marcar o reembolso, que fecha a página. Sem mudança não salva: salvar ensina a categoria do título.
  /// Falso quando havia mudança e ela não foi salva.
  Future<bool> _salvarMudancas() async =>
      createTransaction() ==
          await addDefaultMissingValues(widget.transaction!) ||
      await addTransaction();

  Future<void> editarCategoria() async {
    await pushRoute(
      context,
      AddCategoryPage(
        category: selectedCategory,
        routesToPopAfterDelete: RoutesToPopAfterDelete.One,
      ),
    );
    if (selectedCategory == null) return;
    TransactionCategory category =
        await database.getCategory(selectedCategory!.categoryPk).$2;
    setSelectedCategory(category,
        setIncome: selectedCategory?.income != category.income);
  }

  /// Tela estreita: valor grande, título e categorias em linha.
  Widget cabecalhoDoPainel(Widget titleField) {
    AllWallets wallets = Provider.of<AllWallets>(context);
    TransactionWallet? wallet = wallets.indexedByPk[selectedWalletPk];
    String? primaryCurrency =
        wallets.indexedByPk[appStateSettings["selectedWalletPk"]]?.currency;
    bool otherCurrency = wallet != null && wallet.currency != primaryCurrency;
    bool isLoan = selectedType == TransactionSpecialType.debt ||
        selectedType == TransactionSpecialType.credit;
    bool isTransfer = selectedCategory?.categoryPk == "0";
    String amount = convertToMoney(
      wallets,
      selectedAmount ?? 0,
      decimals: wallet?.decimals,
      currencyKey: wallet?.currency,
      addCurrencyName: otherCurrency,
    );
    String expenseLabel = isAddedToLoanObjective
        ? "paid"
        : isLoan
            ? "lent"
            : isTransfer
                ? "transfer-out"
                : "expense";
    String incomeLabel = isAddedToLoanObjective
        ? "collected"
        : isLoan
            ? "borrowed"
            : isTransfer
                ? "transfer-in"
                : "income";
    bool enableBalanceTransferTab =
        widget.transaction == null && wallets.indexedByPk.length > 1;
    Future<void> transferTabSetting() async {
      if (enableBalanceTransferTab == false) return;
      await openBottomSheet(
        context,
        PopupFramework(
          hasPadding: false,
          child: ShowTransactionsBalanceTransferTabSettingToggle(),
        ),
      );
      _refazer(() {});
    }

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TopoEditar(aoVoltar: voltar, pilulas: [
            Pilula(
              expenseLabel.tr(),
              marcada: selectedIncome == false,
              aoTocar: () => setSelectedIncome(false),
              aoSegurar: transferTabSetting,
            ),
            Pilula(
              incomeLabel.tr(),
              marcada: selectedIncome,
              aoTocar: () => setSelectedIncome(true),
              aoSegurar: transferTabSetting,
            ),
            if (appStateSettings["showTransactionsBalanceTransferTab"] ==
                    true &&
                enableBalanceTransferTab)
              Pilula("transfer".tr(),
                  aoTocar: openTransferBalancePopup,
                  aoSegurar: transferTabSetting),
          ]),
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 6),
            child: CustomContextMenu(
              buttonItems: [
                ContextMenuButtonItem(
                  type: ContextMenuButtonType.copy,
                  onPressed: () {
                    ContextMenuController.removeAny();
                    copyToClipboard(amount);
                  },
                ),
                ContextMenuButtonItem(
                  type: ContextMenuButtonType.paste,
                  onPressed: () async {
                    ContextMenuController.removeAny();
                    double? pasted = await readAmountFromClipboard();
                    if (pasted != null)
                      setSelectedAmount(pasted, pasted.toString());
                  },
                ),
              ],
              tappableBuilder: (onLongPress) => Tappable(
                color: Colors.transparent,
                borderRadius: 16,
                onLongPress: onLongPress,
                onTap: selectAmountPopup,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 14, vertical: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Numero(amount, tamanho: 56),
                      if (otherCurrency)
                        Letra(
                          convertToMoney(
                            wallets,
                            (selectedAmount ?? 0) *
                                amountRatioToPrimaryCurrencyGivenPk(
                                    wallets, selectedWalletPk),
                          ),
                          fraca: true,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          titleField,
          SizedBox(height: 14),
          FitaCategorias(
            escolhida: selectedCategory,
            renda: selectedIncome,
            aoEscolher: setSelectedCategory,
            aoSegurarEscolhida: editarCategoria,
            aoVerTodas: escolherCategoria,
          ),
          if (selectedCategory != null)
            SelectSubcategoryChips(
              setSelectedSubCategory: (category) {
                setSelectedSubCategory(category, toggle: true);
              },
              selectedCategoryPk: selectedCategory!.categoryPk,
              selectedSubCategoryPk: selectedSubCategory?.categoryPk,
              padding: const EdgeInsetsDirectional.only(top: 8),
            ),
          SizedBox(height: 14),
        ],
      ),
    );
  }

  /// Tela estreita: data, conta e tipo em lista.
  Widget camposDoPainel() {
    AllWallets wallets = Provider.of<AllWallets>(context);
    TransactionWallet? wallet = wallets.indexedByPk[selectedWalletPk];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: BlocoLista([
        Campo(
          "Quando",
          getWordedDateShortMore(selectedDate,
              includeYear: selectedDate.year != DateTime.now().year),
          aoTocar: () async {
            DateTime? picked =
                await showCustomDatePicker(context, selectedDate);
            if (picked == null || mounted == false) return;
            _refazer(() {
              selectedDate = selectedDate.copyWith(
                  year: picked.year, month: picked.month, day: picked.day);
            });
          },
          aoSegurar: () {
            _refazer(() {
              selectedDate = DateTime.now();
            });
            openSnackbar(
              SnackbarMessage(
                title: "date-reset".tr(),
                icon: icone(Icons.today_outlined, Icons.today_rounded),
                description: "set-to-current-date-and-time".tr(),
              ),
            );
          },
          depois: Tappable(
            color: Colors.transparent,
            onTap: () async {
              TimeOfDay? picked = await showCustomTimePicker(
                  context, TimeOfDay.fromDateTime(selectedDate));
              if (picked == null || mounted == false) return;
              _refazer(() {
                selectedDate = selectedDate.copyWith(
                    hour: picked.hour, minute: picked.minute);
              });
            },
            child: Container(
              constraints: BoxConstraints(minHeight: 54, minWidth: 48),
              alignment: AlignmentDirectional.center,
              padding: const EdgeInsetsDirectional.only(start: 6, end: 16),
              child: Letra(MaterialLocalizations.of(context).formatTimeOfDay(
                TimeOfDay.fromDateTime(selectedDate),
                alwaysUse24HourFormat:
                    MediaQuery.alwaysUse24HourFormatOf(context),
              )),
            ),
          ),
        ),
        if (wallets.list.length > 1)
          Campo(
            "account".tr(),
            wallet == null ? "" : getWalletStringName(wallets, wallet),
            aoTocar: () async {
              dynamic result = await selectWalletPopup(
                context,
                selectedWallet: wallet,
                allowEditWallet: true,
                allowDeleteWallet: false,
              );
              if (result is TransactionWallet)
                setSelectedWalletPk(result.walletPk);
            },
            aoSegurar: wallet == null
                ? null
                : () => pushRoute(
                      context,
                      AddWalletPage(
                        wallet: wallet,
                        routesToPopAfterDelete:
                            RoutesToPopAfterDelete.PreventDelete,
                      ),
                    ),
          ),
        Campo(
          "Tipo",
          (transactionTypeDisplayToEnum[selectedType] ?? "")
              .toString()
              .toLowerCase()
              .tr(),
          aoTocar: openSelectSpecialTransactionTypeInfo,
        ),
        if (widget.transaction case final aberta?
            when selectedType == null && podeSerReembolso(aberta))
          CampoReembolso(aberta, aoMarcar: _salvarMudancas),
      ]),
    );
  }

  /// Tela estreita: excluir, ação do tipo (pagar, receber) e salvar.
  Widget rodapeDoPainel() {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
          16, 4, 16, MediaQuery.paddingOf(context).bottom + 14),
      child: Row(
        children: [
          if (widget.transaction != null) ...[
            Expanded(
              flex: 3,
              child: Botao(
                "delete".tr(),
                aoTocar: () => deleteTransactionPopup(
                  context,
                  transaction: widget.transaction!,
                  category: selectedCategory,
                  routesToPopAfterDelete: widget.routesToPopAfterDelete,
                ),
              ),
            ),
            SizedBox(width: 8),
          ],
          if (widget.transaction != null && selectedType != null) ...[
            Expanded(
              flex: 4,
              child: Botao(
                getTransactionActionNameFromType(createTransaction()).tr(),
                aoTocar: () => openTransactionActionFromType(
                  context,
                  createTransaction(),
                  runBefore: () async {
                    await addTransaction();
                    popRoute(context);
                  },
                ),
              ),
            ),
            SizedBox(width: 8),
          ],
          Expanded(
            flex: 6,
            child: Botao(
              selectedCategory == null
                  ? "select-category".tr()
                  : selectedAmount == null
                      ? "enter-amount".tr()
                      : "Salvar",
              principal: true,
              aoTocar: () async {
                if (selectedCategory == null) {
                  await escolherCategoria();
                } else if (selectedAmount == null) {
                  selectAmountPopup();
                } else if (await addTransaction()) {
                  popRoute(context);
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}
