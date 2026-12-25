/// Notificações da fila de validação, pelo mesmo plugin que o Cashew já usa nos lembretes dele.
library;

import 'dart:io';

import 'package:budget/struct/notificationsGlobal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

/// O toque na notificação abre a tela Validar (`runNotificationPayLoads`).
const toqueValidar = 'validarBanco';

// Longe dos ids que o Cashew usa (0 a 14 e os das transações futuras).
const _idChegaram = 770001;
const _idLembrete = 770002;
const _horaDoLembrete = 20;

const _detalhes = NotificationDetails(
  android: AndroidNotificationDetails(
    'validarBanco',
    'Transações para validar',
    importance: Importance.high,
    priority: Priority.high,
  ),
);

String _quantas(int n) => n == 1 ? '1 transação' : '$n transações';

/// `novas`: as que entraram na fila nesta leitura. `total`: as que esperam. Com alguma esperando, fica um lembrete
/// para as 20h de cada dia; sem nenhuma, os avisos saem.
Future<void> avisarPendentes({required int novas, required int total}) =>
    // Um de cada vez: o cancelamento de uma fila vazia não pode perder para o agendamento pedido antes dele.
    _ultimo = _ultimo.then((_) => _avisar(novas: novas, total: total));

Future<void> _ultimo = Future.value();

Future<void> _avisar({required int novas, required int total}) async {
  if (kIsWeb || !Platform.isAndroid) return;
  try {
    if (total == 0) {
      await flutterLocalNotificationsPlugin.cancel(_idChegaram);
      await flutterLocalNotificationsPlugin.cancel(_idLembrete);
      return;
    }
    final android =
        flutterLocalNotificationsPlugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (await android?.requestNotificationsPermission() == false) return;
    if (novas > 0) {
      await flutterLocalNotificationsPlugin.show(
        _idChegaram,
        novas == 1 ? 'Chegou 1 transação' : 'Chegaram $novas transações',
        '${_quantas(total)} para validar',
        _detalhes,
        payload: toqueValidar,
      );
    }
    final agora = tz.TZDateTime.now(tz.local);
    var quando = tz.TZDateTime(
        tz.local, agora.year, agora.month, agora.day, _horaDoLembrete);
    if (!quando.isAfter(agora)) quando = quando.add(const Duration(days: 1));
    await flutterLocalNotificationsPlugin.zonedSchedule(
      _idLembrete,
      'Transações para validar',
      '${_quantas(total)} esperando você',
      quando,
      _detalhes,
      payload: toqueValidar,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  } catch (e) {
    // Aviso que não sai não pode derrubar a sincronização.
    debugPrint('Avisos do banco: $e');
  }
}
