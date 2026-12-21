# GBOX IOS VIP — Versão 5.0.17 (build 27)

## Novidades

- Abas do gerenciador de arquivos persistem entre fechamentos do app, incluindo a aba selecionada e a navegação aberta em cada aba.
- Alternância entre abas e botão **+** para criar uma nova aba disponíveis também em telas compactas.
- Favoritos e pastas recentes são salvos localmente; é possível marcar/desmarcar a pasta atual e reabri-la pela lista de atalhos.
- A restauração reaproveita o caminho salvo e evita reexecutar a descoberta global de contêineres quando uma aba já tem destino.
- Rotas persistidas são verificadas para permanecer dentro do respectivo contêiner, inclusive após resolver links simbólicos.
- O estado é gravado de forma atômica em Application Support, com proteção de arquivo do iOS.

## Limites das postagens/reels

A área social não foi incluída nesta build. O painel/API fornecido pelo administrador implementa publicação e distribuição de patches, mas não tem estrutura de posts/vídeos, feed, curtidas, comentários, visualizações ou compartilhamentos. Uma área real depende da extensão do backend, autenticação administrativa, persistência e armazenamento de mídia; a tela não foi simulada com métricas falsas.

## Versão e distribuição

| Campo | Valor |
| --- | --- |
| Versão | 5.0.17 |
| Build | 26 |
| Bundle ID | com.apple.mobile.MobileHouseArrest |

O payload `gbox-ipa-lock-5.0.17-build27.json` permanece com `active: false` e URL de download substituível. Ative-o somente depois de compilar/assinar a IPA e publicar a URL direta correta.

## Verificações

- `python3 tools/validate_patch_security.py` — aprovado após atualizar a asserção que esperava a sessão de abas transitória antiga.
- Chaves dos recursos de localização conferidas sem duplicatas.
- Compilação iOS não executada: este ambiente Linux não tem `swift` nem `xcodebuild`; usar macOS com Xcode ou CodeMagic antes da distribuição.
