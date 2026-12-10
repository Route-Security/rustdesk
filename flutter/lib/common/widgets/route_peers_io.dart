// Route Remote: export / import the machine list as CSV. Same columns as the
// Route panel export (id;apelido;computador;usuario;sistema), plus "favorito",
// so a file works in both directions. Passwords are never exported.
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../common.dart';
import '../../models/platform_model.dart';

const _colunas = ['id', 'apelido', 'computador', 'usuario', 'sistema', 'favorito'];
const _maxBytes = 2000000;
const _maxLinhasPrevia = 200;

class RoutePeersIoButton extends StatelessWidget {
  const RoutePeersIoButton({super.key});

  @override
  Widget build(BuildContext context) {
    final textColor = Theme.of(context).textTheme.titleLarge?.color;
    return PopupMenuButton<int>(
      tooltip: 'Importar ou exportar a lista de máquinas',
      position: PopupMenuPosition.under,
      onSelected: (v) => v == 0 ? exportarListaMaquinas() : importarListaMaquinas(),
      itemBuilder: (context) => [
        _item(0, Icons.file_download_outlined, 'Exportar lista de máquinas…'),
        _item(1, Icons.file_upload_outlined, 'Importar lista de máquinas…'),
      ],
      child: Padding(
        padding: const EdgeInsets.all(4.0),
        child: Icon(Icons.import_export, size: 18, color: textColor),
      ),
    );
  }

  PopupMenuItem<int> _item(int value, IconData icon, String text) =>
      PopupMenuItem<int>(
        value: value,
        height: 40,
        child: Row(children: [
          Icon(icon, size: 18),
          const SizedBox(width: 10),
          Text(text, style: const TextStyle(fontSize: 14)),
        ]),
      );
}

// ------------------------------------------------------------------ exportar

Future<void> exportarListaMaquinas() async {
  final peers = await _peersAtuais();
  if (peers.isEmpty) {
    showToast('Nenhuma máquina na lista para exportar.');
    return;
  }
  final favs = (await bind.mainGetFav()).toSet();
  final hoje = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  String? path = await FilePicker.platform.saveFile(
    dialogTitle: 'Exportar lista de máquinas',
    fileName:
        'route-remote-maquinas-${hoje.year}-${two(hoje.month)}-${two(hoje.day)}.csv',
    type: FileType.custom,
    allowedExtensions: ['csv'],
  );
  if (path == null) return;
  if (!path.toLowerCase().endsWith('.csv')) path = '$path.csv';
  // BOM: Excel abre os acentos corretamente
  final b = StringBuffer('﻿${_colunas.join(';')}\r\n');
  for (final p in peers) {
    final id = p['id'] ?? '';
    b.write([
      id,
      p['alias'],
      p['hostname'],
      p['username'],
      p['platform'],
      favs.contains(id) ? 'sim' : '',
    ].map(_campoCsv).join(';'));
    b.write('\r\n');
  }
  try {
    await File(path).writeAsString(b.toString(), encoding: utf8, flush: true);
  } catch (e) {
    showToast('Não foi possível salvar o arquivo.');
    return;
  }
  showToast(peers.length == 1
      ? '1 máquina exportada.'
      : '${peers.length} máquinas exportadas.');
}

String _campoCsv(Object? v) {
  final s = (v ?? '').toString().replaceAll(RegExp(r'[\r\n]+'), ' ');
  return RegExp(r'[;"]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}

Future<List<Map<String, String>>> _peersAtuais() async {
  final raw = await bind.mainLoadRecentPeersForAb(filter: '');
  if (raw.isEmpty) return [];
  try {
    final list = jsonDecode(raw);
    if (list is! List) return [];
    return list
        .whereType<Map>()
        .map((m) => m.map((k, v) => MapEntry('$k', '${v ?? ''}')))
        .toList();
  } catch (e) {
    return [];
  }
}

// ------------------------------------------------------------------ importar

class _Item {
  _Item(this.linha, this.id, this.apelido, this.computador, this.usuario,
      this.sistema, this.favorito);
  final int linha;
  final String id, apelido, computador, usuario, sistema;
  final bool favorito;
}

class _Nome {
  _Nome(this.item, this.de);
  final _Item item;
  final String de;
}

class _Ignorada {
  _Ignorada(this.linha, this.id, this.motivo);
  final int linha;
  final String id, motivo;
}

class _Plano {
  final novos = <_Item>[];
  final nomes = <_Nome>[];
  final favoritos = <String>[];
  final ignoradas = <_Ignorada>[];
  int iguais = 0;
  int get mudancas => novos.length + nomes.length + favoritos.length;
}

Future<void> importarListaMaquinas() async {
  final r = await FilePicker.platform.pickFiles(
    dialogTitle: 'Importar lista de máquinas',
    type: FileType.custom,
    allowedExtensions: ['csv', 'txt'],
  );
  final path = r?.files.single.path;
  if (path == null) return;
  List<_Item> itens;
  try {
    final f = File(path);
    if (await f.length() > _maxBytes) {
      showToast('Arquivo grande demais (máximo 2 MB).');
      return;
    }
    itens = _lerArquivo(await f.readAsBytes());
  } on FormatException catch (e) {
    showToast(e.message, timeout: const Duration(seconds: 5));
    return;
  } catch (e) {
    showToast('Não foi possível ler o arquivo.');
    return;
  }
  _mostrarPrevia(await _planejar(itens));
}

final _idValido = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

List<_Item> _lerArquivo(List<int> bytes) {
  String texto;
  try {
    texto = utf8.decode(bytes);
  } on FormatException {
    texto = latin1.decode(bytes); // CSV salvo pelo Excel em ANSI
  }
  texto = texto.replaceFirst('﻿', '');
  if (texto.trim().isEmpty) throw const FormatException('O arquivo está vazio.');
  final primeira = texto.split(RegExp(r'\r?\n')).first;
  final sep = [';', ',', '\t'].reduce(
      (a, b) => primeira.split(a).length >= primeira.split(b).length ? a : b);
  final linhas = _lerCsv(texto, sep);
  final cab = linhas.first.map(_normalizar).toList();
  int col(Set<String> nomes) => cab.indexWhere((c) => nomes.contains(c));
  var ci = col({'id', 'dispositivo_id', 'id do dispositivo'});
  var ca = col({'apelido', 'nome', 'alias'});
  final cc = col({'computador', 'hostname'});
  final cu = col({'usuario', 'username'});
  final cs = col({'sistema', 'platform', 'plataforma'});
  final cf = col({'favorito'});
  var inicio = 1;
  if (ci < 0) {
    final c0 = linhas.first.isEmpty ? '' : linhas.first[0].replaceAll(RegExp(r'\s'), '');
    if (RegExp(r'^\d{6,12}$').hasMatch(c0)) {
      ci = 0; // sem cabecalho: ID na 1a coluna, apelido na 2a
      ca = linhas.first.length > 1 ? 1 : -1;
      inicio = 0;
    } else {
      throw const FormatException(
          'Não encontrei a coluna "id". Use uma lista exportada pelo Route Remote ou pelo painel da Route.');
    }
  }
  String pega(List<String> l, int c) => c >= 0 && c < l.length ? l[c].trim() : '';
  final itens = <_Item>[];
  for (var n = inicio; n < linhas.length; n++) {
    final l = linhas[n];
    if (l.every((c) => c.trim().isEmpty)) continue;
    itens.add(_Item(
      n + 1,
      pega(l, ci).replaceAll(RegExp(r'\s'), ''),
      pega(l, ca),
      pega(l, cc),
      pega(l, cu),
      _plataforma(pega(l, cs)),
      RegExp(r'^(sim|s|x|1|y|yes|true)$', caseSensitive: false)
          .hasMatch(pega(l, cf)),
    ));
  }
  return itens;
}

List<List<String>> _lerCsv(String texto, String sep) {
  final linhas = <List<String>>[];
  var linha = <String>[];
  var campo = StringBuffer();
  var aspas = false;
  for (var i = 0; i < texto.length; i++) {
    final c = texto[i];
    if (aspas) {
      if (c == '"') {
        if (i + 1 < texto.length && texto[i + 1] == '"') {
          campo.write('"');
          i++;
        } else {
          aspas = false;
        }
      } else {
        campo.write(c);
      }
    } else if (c == '"') {
      aspas = true;
    } else if (c == sep) {
      linha.add(campo.toString());
      campo = StringBuffer();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < texto.length && texto[i + 1] == '\n') i++;
      linha.add(campo.toString());
      campo = StringBuffer();
      linhas.add(linha);
      linha = <String>[];
    } else {
      campo.write(c);
    }
  }
  if (campo.isNotEmpty || linha.isNotEmpty) {
    linha.add(campo.toString());
    linhas.add(linha);
  }
  return linhas;
}

String _normalizar(String s) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüç';
  const para = 'aaaaaeeeeiiiiooooouuuuc';
  final b = StringBuffer();
  for (final ch in s.trim().toLowerCase().split('')) {
    final k = de.indexOf(ch);
    b.write(k >= 0 ? para[k] : ch);
  }
  return b.toString();
}

// Painel: "windows / Windows 11 Pro", "ubuntu / Linux 24.04"; cliente: "Windows", "Linux".
String _plataforma(String s) {
  final t = s.toLowerCase();
  if (t.isEmpty) return '';
  if (t.contains('windows')) return 'Windows';
  if (t.contains('mac')) return 'Mac OS';
  if (t.contains('android')) return 'Android';
  return 'Linux';
}

Future<_Plano> _planejar(List<_Item> itens) async {
  final atuais = {for (final p in await _peersAtuais()) p['id'] ?? '': p};
  final favs = (await bind.mainGetFav()).toSet();
  final meuId = (await bind.mainGetMyId()).replaceAll(' ', '');
  final plano = _Plano();
  final vistos = <String>{};
  for (final it in itens) {
    if (!_idValido.hasMatch(it.id)) {
      plano.ignoradas.add(_Ignorada(it.linha, it.id, 'ID inválido'));
      continue;
    }
    if (!vistos.add(it.id)) {
      plano.ignoradas.add(_Ignorada(it.linha, it.id, 'ID repetido no arquivo'));
      continue;
    }
    if (it.id == meuId) {
      plano.ignoradas.add(_Ignorada(it.linha, it.id, 'é este computador'));
      continue;
    }
    final atual = atuais[it.id];
    var mudou = false;
    if (atual == null) {
      plano.novos.add(it);
      mudou = true;
    } else if (it.apelido.isNotEmpty && it.apelido != (atual['alias'] ?? '')) {
      plano.nomes.add(_Nome(it, atual['alias'] ?? ''));
      mudou = true;
    }
    if (it.favorito && !favs.contains(it.id)) {
      plano.favoritos.add(it.id);
      mudou = true;
    }
    if (!mudou) plano.iguais++;
  }
  return plano;
}

Future<void> _aplicar(_Plano plano) async {
  var falhas = 0;
  Future<void> grava(_Item it) async {
    final ok = await bind.mainImportPeer(
        id: it.id,
        alias: it.apelido,
        username: it.usuario,
        hostname: it.computador,
        platform: it.sistema);
    if (!ok) falhas++;
  }

  for (final it in plano.novos) {
    await grava(it);
  }
  for (final n in plano.nomes) {
    await grava(n.item);
  }
  if (plano.favoritos.isNotEmpty) {
    final favs = (await bind.mainGetFav()).toList();
    for (final id in plano.favoritos) {
      if (!favs.contains(id)) favs.add(id);
    }
    await bind.mainStoreFav(favs: favs);
    bind.mainLoadFavPeers();
  }
  bind.mainLoadRecentPeers();
  final partes = <String>[
    if (plano.novos.isNotEmpty)
      '${plano.novos.length} ${plano.novos.length == 1 ? 'máquina adicionada' : 'máquinas adicionadas'}',
    if (plano.nomes.isNotEmpty)
      '${plano.nomes.length} ${plano.nomes.length == 1 ? 'nome atualizado' : 'nomes atualizados'}',
    if (plano.favoritos.isNotEmpty) '${plano.favoritos.length} em Favoritos',
  ];
  showToast(falhas > 0
      ? '${partes.join(' · ')} ($falhas com erro)'
      : partes.join(' · '));
}

void _mostrarPrevia(_Plano plano) {
  gFFI.dialogManager.show((setState, close, context) {
    final muda = plano.mudancas > 0;
    final theme = Theme.of(context);
    final fraco = theme.textTheme.bodySmall?.color?.withOpacity(0.7);

    Future<void> importar() async {
      close();
      await _aplicar(plano);
    }

    Widget linha(String id, String? de, String para) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 100,
                child: Text(id,
                    style: const TextStyle(
                        fontFamily: 'monospace', fontWeight: FontWeight.w600))),
            if (de != null) ...[
              Flexible(
                  child: Text(de.isEmpty ? 'sem nome' : de,
                      style: TextStyle(
                          color: fraco, decoration: TextDecoration.lineThrough))),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text('→', style: TextStyle(color: fraco))),
            ],
            Flexible(child: Text(para)),
          ]),
        );

    Widget grupo(String titulo, List<Widget> linhas, int total) => Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$titulo · $total',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.8,
                    color: fraco)),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 170),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  border: Border.all(color: theme.dividerColor),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SingleChildScrollView(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      ...linhas.take(_maxLinhasPrevia),
                      if (total > _maxLinhasPrevia)
                        Text('… e mais ${total - _maxLinhasPrevia}',
                            style: TextStyle(color: fraco)),
                    ])),
              ),
            ),
          ]),
        );

    String nomeDe(_Item it) => it.apelido.isNotEmpty
        ? it.apelido
        : (it.computador.isNotEmpty ? it.computador : '—');

    final resumo = <String>[
      if (plano.iguais > 0)
        '${plano.iguais} já ${plano.iguais == 1 ? 'estava' : 'estavam'} na lista',
      if (plano.favoritos.isNotEmpty) '${plano.favoritos.length} vão para Favoritos',
    ].join(' · ');

    return CustomAlertDialog(
      title: const Text('Importar lista de máquinas'),
      contentBoxConstraints: const BoxConstraints(maxWidth: 520, minWidth: 420),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(muda
              ? 'Confira antes de importar. Máquinas que você já tem só recebem o nome; '
                  'senha salva e ajustes não mudam. Senhas não vêm no arquivo.'
              : 'Nada para importar: as máquinas do arquivo já estão na sua lista.'),
          if (plano.novos.isNotEmpty)
            grupo(
                'MÁQUINAS NOVAS',
                plano.novos.map((it) => linha(it.id, null, nomeDe(it))).toList(),
                plano.novos.length),
          if (plano.nomes.isNotEmpty)
            grupo(
                'NOMES ALTERADOS',
                plano.nomes
                    .map((n) => linha(n.item.id, n.de, n.item.apelido))
                    .toList(),
                plano.nomes.length),
          if (plano.ignoradas.isNotEmpty)
            grupo(
                'IGNORADAS',
                plano.ignoradas
                    .map((g) => linha(g.id.isEmpty ? '—' : g.id, null,
                        'linha ${g.linha}: ${g.motivo}'))
                    .toList(),
                plano.ignoradas.length),
          if (resumo.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(resumo, style: TextStyle(fontSize: 13, color: fraco)),
            ),
        ],
      ),
      actions: [
        dialogButton(muda ? 'Cancel' : 'Close',
            onPressed: close, isOutline: muda),
        if (muda)
          dialogButton('Importar',
              icon: const Icon(Icons.file_upload_outlined), onPressed: importar),
      ],
      onSubmit: muda ? importar : close,
      onCancel: close,
    );
  });
}
