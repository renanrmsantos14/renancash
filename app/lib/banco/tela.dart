/// Configurações › Banco: a única tela nova do app, feita com os componentes do Cashew. Textos direto em pt-BR, para
/// não mexer nas traduções do original.
library;

import 'dart:io';

import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:budget/banco/importar_backup.dart';
import 'package:budget/banco/tela_validar.dart';
import 'package:budget/banco/atualizador.dart';
import 'package:budget/banco/banco.dart' as servico_global show banco;
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/cashew.dart' show diaDe, moedaDoBanco;
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/editWalletsPage.dart' show selectWalletPopup;
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/animatedExpanded.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/radioItems.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/statusBox.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/transactionEntry/transactionEntryTag.dart'
    show TransactionTag;
import 'package:budget/widgets/util/showDatePicker.dart';
import 'package:budget/widgets/viewAllTransactionsButton.dart'
    show LowKeyButton;
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

const _carteiraNova = 'Carteira nova';
const _continuaCarteira = 'Continua a carteira…';

IconData _icone(IconData contornado, IconData arredondado) =>
    appStateSettings['outlinedIcons'] == true ? contornado : arredondado;

Future<String> _nomeDoAparelho() async {
  try {
    return (await DeviceInfoPlugin().androidInfo).model;
  } catch (_) {
    return 'Celular';
  }
}

class TelaBanco extends StatefulWidget {
  const TelaBanco({this.servico, super.key});

  /// Nos testes, um serviço falso. No app, o global.
  final ServicoBanco? servico;

  @override
  State<TelaBanco> createState() => _TelaBancoState();
}

class _TelaBancoState extends State<TelaBanco> {
  late final ServicoBanco _servico = widget.servico ?? servico_global.banco;

  final _senha = TextEditingController();

  late final _endereco =
      TextEditingController(text: _servico.estado.value.endereco);
  bool _avancado = false;
  bool _ocupado = false;
  bool _procurando = false;
  String? _erro;

  // O que foi mexido e ainda não foi salvo. Vazio = a tela mostra o que está guardado.
  final _marcas = <String, bool>{};
  final _carteiras = <String, TransactionWallet>{};
  DateTime? _data;

  @override
  void initState() {
    super.initState();
    // Sem internet: quem acabou de apagar uma carteira já vê a conta parada.
    _servico.conferirCarteiras();
  }

  @override
  void dispose() {
    _senha.dispose();
    _endereco.dispose();
    super.dispose();
  }

  Set<String> _marcadasGuardadas(EstadoBanco estado) => {
        for (final e in estado.escolhidas) e.id,
      }..removeAll([for (final e in estado.contasSemCarteira) e.id]);

  bool _marcada(EstadoBanco estado, String id) =>
      _marcas[id] ?? _marcadasGuardadas(estado).contains(id);

  DateTime _dataGuardada(EstadoBanco estado) {
    final hoje = DateTime.now();
    return estado.dataInicio ?? DateTime(hoje.year, hoje.month);
  }

  bool _alterado(EstadoBanco estado) {
    final guardadas = _marcadasGuardadas(estado);
    return _marcas.entries.any((m) => m.value != guardadas.contains(m.key)) ||
        _carteiras.keys.any((id) => _marcada(estado, id)) ||
        _data != null && diaDe(_data!) != diaDe(_dataGuardada(estado));
  }

  /// As contas marcadas. As desconectadas no banco, que não têm caixa, o serviço mantém sozinho.
  List<EscolhaDeConta> _escolhas(EstadoBanco estado) => [
        for (final c in estado.contas)
          if (!c.removida && _marcada(estado, c.id))
            (conta: c.id, carteira: _carteiras[c.id]?.walletPk),
      ];

  void _descartarEdicoes() {
    _marcas.clear();
    _carteiras.clear();
    _data = null;
  }

  /// Roda uma ação do serviço com os botões travados e mostra o erro que ela devolver.
  Future<bool> _executar(Future<String?> Function() acao) async {
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    final erro = await acao();
    if (mounted) {
      setState(() {
        _ocupado = false;
        _erro = erro;
      });
    }
    return erro == null;
  }

  Future<void> _conectar(EstadoBanco estado) async {
    final endereco = _endereco.text;
    final senha = _senha.text;
    if (senha.isEmpty || _ocupado) return;
    final conectou = await _executar(() async => _servico.parear(
          endereco: endereco,
          senha: senha,
          nomeDoAparelho: await _nomeDoAparelho(),
        ));
    if (conectou && mounted) _senha.clear();
  }

  Future<void> _salvar(EstadoBanco estado) async {
    final escolhas = _escolhas(estado);
    final data = _data ?? _dataGuardada(estado);
    final salvou = await _executar(
        () => _servico.escolherContas(contas: escolhas, dataInicio: data));
    if (!salvou) return;
    if (mounted) setState(_descartarEdicoes);
    await _servico.sincronizar();
  }

  Future<void> _escolherData(EstadoBanco estado) async {
    final data =
        await showCustomDatePicker(context, _data ?? _dataGuardada(estado));
    if (data != null && mounted) setState(() => _data = data);
  }

  Future<void> _escolherCarteira(String conta) async {
    final escolha = await openBottomSheet(
      context,
      PopupFramework(
        title: 'Carteira',
        showCloseButton: true,
        child: Builder(
          builder: (context) => RadioItems<String>(
            items: const [_carteiraNova, _continuaCarteira],
            initial: _carteiras.containsKey(conta)
                ? _continuaCarteira
                : _carteiraNova,
            onChanged: (item) => popRoute(context, item),
          ),
        ),
      ),
    );
    if (escolha == _carteiraNova && mounted) {
      setState(() => _carteiras.remove(conta));
    }
    if (escolha != _continuaCarteira || !mounted) return;
    final carteira = await selectWalletPopup(
      context,
      title: 'Continua a carteira',
      allowEditWallet: false,
      selectedWallet: _carteiras[conta],
      removeWalletPks: [
        for (final w in Provider.of<AllWallets>(context, listen: false).list)
          if (w.currency != moedaDoBanco) w.walletPk,
      ],
    );
    if (carteira != null && mounted) {
      setState(() => _carteiras[conta] = carteira);
    }
  }

  Future<void> _desconectar() async {
    final confirmou = await openPopup<bool>(
      context,
      title: 'Desconectar?',
      description:
          'As transações que já entraram continuam no app. No servidor, o acesso deste aparelho vale até ser revogado no painel.',
      icon: _icone(Icons.link_off_outlined, Icons.link_off_rounded),
      onCancelLabel: 'Cancelar',
      onCancel: () => popRoute(context, false),
      onSubmitLabel: 'Desconectar',
      onSubmit: () => popRoute(context, true),
    );
    if (confirmou != true || !mounted) return;
    setState(_descartarEdicoes);
    await _executar(_servico.desconectar);
  }

  bool _importando = false;

  Future<void> _importarBackup() async {
    final escolha = await FilePicker.platform.pickFiles();
    final caminho = escolha?.files.single.path;
    if (caminho == null || !mounted) return;
    setState(() => _importando = true);
    String titulo, texto;
    try {
      final r =
          await importarDoBackup(File(caminho), await getTemporaryDirectory());
      titulo = 'Backup importado';
      texto = '${r.categorias} categorias, ${r.titulos} títulos e '
          '${r.orcamentos} orçamentos novos';
      await _servico.atualizarPendentes();
    } catch (_) {
      // O texto do erro pode trazer conteúdo do arquivo.
      titulo = 'Não deu para importar';
      texto = 'Escolha um arquivo de backup do Cashew.';
    }
    if (mounted) setState(() => _importando = false);
    openSnackbar(SnackbarMessage(title: titulo, description: texto));
  }

  Future<void> _procurarAtualizacao() async {
    setState(() => _procurando = true);
    await procurarAtualizacaoAgora(context);
    if (mounted) setState(() => _procurando = false);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<EstadoBanco>(
      valueListenable: _servico.estado,
      builder: (context, estado, _) => WillPopScope(
        onWillPop: () async {
          if (!_alterado(estado)) return true;
          // O mesmo aviso das outras telas de edição do Cashew.
          discardChangesPopup(context, forceShow: true);
          return false;
        },
        child: PageFramework(
          title: 'Banco',
          dragDownToDismiss: true,
          horizontalPaddingConstrained: true,
          resizeToAvoidBottomInset: true,
          listWidgets: [
            if (!estado.conectado)
              ..._formulario(estado)
            else ...[
              EntradaValidar(servico: _servico),
              if (estado.reconectar) ...[
                _caixa('Conecte de novo',
                    'O servidor recusou este aparelho. Digite a senha do servidor.'),
                ..._formulario(estado),
                if (estado.escolhidas.isNotEmpty) ...[
                  const SettingsHeader(title: 'Contas'),
                  for (final e in estado.escolhidas)
                    _linhaGuardada(e, description: e.bank),
                ],
              ] else ...[
                ..._leitura(estado),
                ..._contas(estado),
                if (_erro != null) _caixa('Não deu certo', _erro!),
                if (_botaoSalvar(estado) case final botao?) botao,
              ],
              SettingsContainer(
                title: 'Desconectar',
                icon: _icone(Icons.link_off_outlined, Icons.link_off_rounded),
                onTap: _ocupado ? null : _desconectar,
              ),
            ],
            SettingsContainer(
              title: 'Importar do backup do Cashew',
              description: 'Categorias, títulos ensinados e orçamentos',
              icon: _icone(Icons.category_outlined, Icons.category_rounded),
              onTap: _importando ? null : _importarBackup,
            ),
            SettingsContainer(
              title: 'Procurar atualização',
              description: switch (packageInfoGlobal) {
                final app? => 'Versão ${app.version} (${app.buildNumber})',
                null => null,
              },
              icon: _icone(
                  Icons.system_update_outlined, Icons.system_update_rounded),
              onTap: _procurando ? null : _procurarAtualizacao,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _formulario(EstadoBanco estado) => [
        const SizedBox(height: 8),
        TextInput(
          labelText: 'Senha do servidor',
          controller: _senha,
          obscureText: true,
          autocorrect: false,
          textCapitalization: TextCapitalization.none,
          keyboardType: TextInputType.visiblePassword,
          icon: _icone(Icons.lock_outline, Icons.lock_rounded),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _conectar(estado),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 0, 8),
            child: LowKeyButton(
              text: 'Avançado',
              onTap: () => setState(() => _avancado = !_avancado),
            ),
          ),
        ),
        AnimatedExpanded(
          expand: _avancado,
          // Recolhido, o campo continua na árvore: sem isto o "próximo" do teclado cairia nele.
          child: ExcludeFocus(
            excluding: !_avancado,
            child: TextInput(
              labelText: 'Endereço do servidor',
              controller: _endereco,
              autocorrect: false,
              textCapitalization: TextCapitalization.none,
              keyboardType: TextInputType.url,
            ),
          ),
        ),
        if (_erro != null) _caixa('Não conectou', _erro!),
        _botao(
          label: _ocupado ? 'Conectando…' : 'Conectar',
          carregando: _ocupado,
          habilitado: _senha.text.isNotEmpty && !_ocupado,
          onTap: () => _conectar(estado),
        ),
      ];

  List<Widget> _leitura(EstadoBanco estado) {
    final ultima = estado.ultimaSincronizacao;
    // Uma linha, como as outras ações das Configurações: o botão cheio fica para "Conectar" e "Salvar contas".
    return [
      SettingsContainer(
        title: estado.sincronizando ? 'Sincronizando…' : 'Sincronizar agora',
        description: ultima == null
            ? 'Nenhuma leitura ainda'
            : 'Última leitura: ${DateFormat("dd/MM/yyyy 'às' HH:mm").format(ultima)}',
        icon: _icone(Icons.sync_outlined, Icons.sync_rounded),
        onTap: estado.sincronizando || _ocupado ? null : _servico.sincronizar,
        afterWidget: estado.sincronizando
            ? const SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 3),
              )
            : null,
      ),
      if (estado.ultimoErro != null)
        _caixa('Não sincronizou', estado.ultimoErro!),
    ];
  }

  /// Nem conta ativa no servidor, nem conta escolhida: não há lista para mostrar.
  bool _semContas(EstadoBanco estado) =>
      estado.escolhidas.isEmpty && estado.contas.every((c) => c.removida);

  List<Widget> _contas(EstadoBanco estado) {
    final ativas = [
      for (final c in estado.contas)
        if (!c.removida) c,
    ];
    final idsAtivos = {for (final c in ativas) c.id};
    final desconectadas = [
      for (final e in estado.escolhidas)
        if (!idsAtivos.contains(e.id)) e,
    ];
    if (_semContas(estado)) {
      // Sem uma leitura boa não dá para saber se o servidor tem contas.
      if (estado.sincronizando || estado.ultimoErro != null) return [];
      return [
        _caixa(
          'Sem contas no servidor',
          'Conecte o banco no painel do servidor e sincronize.',
          erro: false,
        ),
      ];
    }

    final escolhidas = {for (final e in estado.escolhidas) e.id};
    final semCarteira = {for (final e in estado.contasSemCarteira) e.id};
    // Na primeira escolha todas são novas: a etiqueta não diria nada.
    final novas = estado.escolhidas.isEmpty
        ? <String>{}
        : {for (final c in estado.contasNovas) c.id};
    return [
      const SettingsHeader(title: 'Contas'),
      for (final c in ativas) ...[
        _linhaDaConta(
          estado,
          c,
          nova: novas.contains(c.id),
          semCarteira: semCarteira.contains(c.id),
        ),
        // A parada também escolhe: a carteira dela pode ter ido para outra moeda.
        if ((!escolhidas.contains(c.id) || semCarteira.contains(c.id)) &&
            _marcada(estado, c.id))
          _linhaDaCarteira(c.id),
      ],
      for (final e in desconectadas)
        _linhaGuardada(e, description: 'Desconectada no banco'),
      SettingsContainer(
        title: 'Começar em',
        description:
            'Entram as transações a partir de ${DateFormat('dd/MM/yyyy').format(_data ?? _dataGuardada(estado))}.',
        icon:
            _icone(Icons.calendar_today_outlined, Icons.calendar_today_rounded),
        onTap: () => _escolherData(estado),
      ),
    ];
  }

  /// Só com alteração por salvar, ou na primeira escolha (aí desabilitado até marcar uma conta).
  Widget? _botaoSalvar(EstadoBanco estado) {
    final alterado = _alterado(estado);
    if (_semContas(estado) || !alterado && estado.escolhidas.isNotEmpty) {
      return null;
    }
    final vazio = _escolhas(estado).isEmpty && estado.escolhidas.isEmpty;
    return _botao(
      label: 'Salvar contas',
      carregando: _ocupado,
      habilitado: alterado && !vazio && !_ocupado && !estado.sincronizando,
      onTap: () => _salvar(estado),
    );
  }

  Widget _linhaDaConta(
    EstadoBanco estado,
    ContaBanco conta, {
    required bool nova,
    required bool semCarteira,
  }) {
    final marcada = _marcada(estado, conta.id);
    void alternar() => setState(() => _marcas[conta.id] = !marcada);
    return MergeSemantics(
      child: SettingsContainer(
        key: ValueKey('conta-${conta.id}'),
        title: conta.name ?? 'Conta sem nome',
        description: semCarteira && !marcada
            ? 'A carteira desta conta foi apagada ou deixou de estar em real. Marque de novo para criar a carteira e trazer as transações de volta.'
            : conta.bank,
        icon: _iconeDoTipo(conta.type),
        onTap: alternar,
        afterWidget: Row(
          children: [
            if (nova)
              TransactionTag(
                name: 'Nova',
                color: Theme.of(context).colorScheme.primary,
                margin: const EdgeInsetsDirectional.only(start: 8),
                padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 7, vertical: 2),
              ),
            Checkbox(
              value: marcada,
              onChanged: (_) => alternar(),
              activeColor: Theme.of(context).colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }

  /// Onde a conta recém-marcada vai lançar.
  Widget _linhaDaCarteira(String conta) {
    final carteira = _carteiras[conta];
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 46),
      child: SettingsContainer(
        key: ValueKey('carteira-$conta'),
        title: carteira == null
            ? _carteiraNova
            : 'Continua a carteira ${carteira.name}',
        icon: _icone(Icons.account_balance_wallet_outlined,
            Icons.account_balance_wallet_rounded),
        iconSize: 22,
        verticalPadding: 6,
        onTap: () => _escolherCarteira(conta),
        afterWidget: MoreChevron(
            color: Theme.of(context).colorScheme.secondary, size: 26),
      ),
    );
  }

  /// Conta escolhida que aqui não dá para marcar nem desmarcar.
  Widget _linhaGuardada(ContaEscolhida conta, {String? description}) =>
      SettingsContainer(
        title: conta.name ?? 'Conta sem nome',
        description: description,
        icon: _iconeDoTipo(conta.type),
      );

  IconData _iconeDoTipo(String tipo) => tipo == 'CREDIT'
      ? _icone(Icons.credit_card_outlined, Icons.credit_card_rounded)
      : _icone(Icons.account_balance_outlined, Icons.account_balance_rounded);

  /// Erro ou aviso, na caixa que o Cashew usa para isso.
  Widget _caixa(String titulo, String texto, {bool erro = true}) {
    final cores = Theme.of(context).colorScheme;
    return StatusBox(
      title: titulo,
      description: texto,
      icon: erro
          ? _icone(Icons.warning_outlined, Icons.warning_rounded)
          : _icone(Icons.info_outlined, Icons.info_rounded),
      color: erro ? cores.error : cores.secondary,
      padding:
          const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 6),
    );
  }

  Widget _botao({
    required String label,
    required bool carregando,
    required bool habilitado,
    required VoidCallback onTap,
  }) =>
      Padding(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 10),
        child: Column(
          children: [
            Button(
              label: label,
              onTap: onTap,
              disabled: !habilitado,
              // Com fonte grande em tela estreita o texto quebra em vez de estourar.
              flexibleLayout: true,
            ),
            if (carregando)
              const Padding(
                padding: EdgeInsetsDirectional.only(top: 8),
                child: LinearProgressIndicator(
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                ),
              ),
          ],
        ),
      );
}
