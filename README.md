# FILZA EXTERNAL V1000 V5

Esta versão parte diretamente do `Base.zip` fornecido.

- Versão de atualização: `5.0.7` (build `12`), superior à IPA anterior (`5.0.6`, build `11`).

- SHA-256 do arquivo de origem: `18c10605db6a9e04f3a7be09ad9076e41ec22f0d6258c9ce81f18159ca615fcc`
- Projeto: `TOMMY-EXTERNAL-20k7-master/ThreeOneOSFive.xcodeproj`
- Scheme: `FILZA EXTERNAL V1000`
- Bundle ID preservado da base: `com.apple.mobile.MobileHouseArrest`
- A validação de licença continua em `https://filza.gboxiosvip.com.br/admin/api/validar_key.php`. Somente catálogo remoto, download de `.3105`, bloqueio, avisos e contador usam `https://uploads.gboxiosvip.com.br/api/v1`, sem Telegram. A chamada do catálogo envia a chave salva em `X-Filza-Key` e o identificador do dispositivo em `X-Filza-Device`.

## Alterações aplicadas

- Validação de integridade compatível com recursos de mídia reempacotados pelo iOS.
- Switch horizontal arrastável, seleção persistente e exclusividade apenas na mesma categoria.
- `Patchs`/`Patch` agrupados em `Outros` e ciclo automático de seleção, abertura do jogo e aplicação/restauração temporizada.
- Pacotes baixados com nomes opacos SHA-256 `.r7v`; o cache local é cifrado com AES-GCM e protegido por classe de arquivo do iOS em Application Support oculto.
- A descriptografia de pacotes ocorre em memória para inspeção/aplicação; o app não cria nem sincroniza `.workspaces` plaintext e remove diretórios legados no início.
- A proteção em repouso é verificada antes de um cache ser tratado como baixado; uma entrada plaintext legada é migrada ou descartada.
- Painel Filza, ícone/identidade sem arte Tommy e seis categorias online, incluindo `AP`.
- Tela de ativação em português do Brasil, com o versículo original de Provérbios 16:3 restaurado.
- No modo `MANUAL`, exibe a orientação para ativar o patch aos 40%, aguardar o lobby, desativar e voltar ao jogo.
- A lista de patches é exclusivamente remota: não há pacotes oficiais embutidos na IPA nem cartões locais de fallback. Nome, categoria, rank, imagem e substituições de pacote vêm do site no próximo refresh, mantendo o mesmo `public_id`.

## Central de conversas

- A aba Chat agora abre uma central estilo WhatsApp com Chat Global fixado e sem abertura automática.
- Conversas privadas, busca por nome/@username, perfil compartilhado, mensagens, respostas, estados de entrega/leitura, copiar, excluir, denunciar e detalhes usam as rotas do mesmo backend administrativo.
- O contrato de integração está em `CONTRATO-CENTRAL-CONVERSAS.md`.

## Build

Duas automações produzem a mesma IPA unsigned. A assinatura para instalação deve ser feita separadamente.

### GitHub Actions

O workflow não acompanha este pacote de propósito: o `GITHUB_TOKEN` padrão não tem o escopo
`workflows`, então qualquer arquivo novo em `.github/workflows/` faz o push ser recusado pelo
GitHub. Para usar o GitHub Actions, crie o arquivo pela interface web (Add file > Create new file >
`.github/workflows/build.yml`) e cole o conteúdo de `build-github-actions.yml`. Quem preferir
automatizar o push precisa de um token com a permissão `workflows`.

### CodeMagic

`codemagic.yaml` na raiz, workflow `filza-unsigned-ipa`. O arquivo repete os mesmos passos do
GitHub Actions: testes de regressão, compilação do `AirliftFFI.xcframework` em Rust, auditorias,
`xcodebuild archive` sem assinatura, conferência de identidade/bundle ID e publicação do artefato
`build/Filza-External-V1000-unsigned.ipa`.

O `AirliftFFI.xcframework` é sempre gerado no build (`AirliftFFI/build-ios-device.sh`), por isso ele
não é versionado. Também não é versionada a biblioteca estática `ThreeOneOSFive/libs/libidevice_ffi.a`:
ela era um artefato antigo de build (57 MB) sem nenhuma referência no `project.pbxproj`, nos scripts
ou no CI, e os símbolos `idevice_*` usados pelo Swift vêm do próprio `libairlift_ffi.a`.

### Tamanho do repositório

O ZIP de origem tinha 30,78 MB (limite de importação de 25 MB). Removendo o artefato órfão o pacote
ficou em 21,1 MB, sem alterar uma única linha de código-fonte, recurso, vídeo ou ícone do app.
