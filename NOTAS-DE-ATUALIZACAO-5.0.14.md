# GBOX IOS VIP — Versão 5.0.14 (build 24)

Build 24 mantém a versão comercial 5.0.14, adiciona um gerenciador de arquivos separado e aplica a identidade visual GBOX em
verde-floresta escuro, com superfícies mais discretas e cartões refinados. A
tela de ativação agora oferece compra de chave e o atalho “Seja revendedor”
para o canal oficial protegido da GBOX; a tela inicial também inclui o acesso
direto à compra.

Nesta revisão, o ícone quadrado enviado foi aplicado ao AppIcon e à marca da
interface; a arte vertical foi adicionada como imagem de fundo com uma camada
escura para preservar o contraste. O nome que aparece no iPhone é configurável
por `APP_DISPLAY_NAME` no `codemagic.yaml` (ou no mesmo build setting ao compilar
diretamente no Xcode). As miniaturas de produtos agora aceitam campos de imagem
comuns da API e resolvem caminhos relativos no domínio de uploads via HTTPS.

As chamadas de política `/ipa_lock` e `/check_msg` passam a enviar
`app_id=gbox`, para que o gerenciador configure as políticas deste app sem
afetar o cliente Black Mods. O seletor não altera a validação da licença nem o
catálogo de patches. O esquema e as configurações da IPA Black Mods não foram
modificados.

Esta build também inclui correção para reconciliar o estado dos patches persistentes ao retornar ao app, quando o catálogo remoto termina de carregar. A atualização evita que uma sincronização inicial vazia deixe os cartões de textura aparentando estarem desativados. O patch aplicado não é restaurado por essa reconciliação.

Esta build também preserva as melhorias de estabilidade para rolagem, download
de patches e permanência da chave descritas abaixo.


## 4. Gerenciador de arquivos separado

- Nova aba **Arquivos** na navegação principal, independente de Patchs e Tutoriais.
- A tela inicial do navegador mantém a lista existente de outros apps e acrescenta uma entrada **Documentos** para o armazenamento local deste app.
- Documentos abre no navegador existente e usa apenas acesso normal ao sandbox do app; o navegador dos demais contêineres conserva o mecanismo e o fluxo já projetados. O gerenciador permite copiar/mover itens entre abas, importar/guardar arquivos e organizar o conteúdo manualmente; nada é limpo automaticamente.
- O caminho local fica confinado a `Documents` e não solicita a concessão de acesso elevado. A alteração não amplia o mecanismo de injeção.

## 1. Rolagem mais leve (travadas)

- **Imagens dos patches com cache e redução de resolução.** As miniaturas do
  catálogo usavam `AsyncImage`, que baixa e decodifica a imagem inteira na
  thread principal toda vez que um cartão volta para a tela. Agora existe um
  carregador próprio (`RemoteImageLoader`) com cache em memória limitado,
  redução de resolução via ImageIO e download fora da thread principal.
- **Blurs removidos de dentro das listas.** Os `ultraThinMaterial` (blur ao
  vivo) que ficavam atrás dos cartões e barras dentro do scroll foram trocados
  por fundos sólidos equivalentes. O resultado visual é praticamente o mesmo e
  o custo por quadro cai bastante em aparelhos mais antigos.
- **O painel inteiro não é mais redesenhado a cada segundo.** O contador da
  licença vivia no estado da tela principal; cada tique invalidava cabeçalho,
  cartões e rodapé. Agora o relógio é um componente isolado que redesenha
  apenas o próprio texto.
- **Consultas periódicas mais espaçadas e sem publicação redundante.** A
  contagem de chaves ativas passou de 15 s para 60 s e só publica quando o
  valor muda. O catálogo só é republicado quando realmente mudou.
- **Catálogo não desaparece mais quando o servidor oscila.** Antes, qualquer
  falha de rede zerava a lista de patches (a tela piscava e recriava tudo).
  Agora os cartões permanecem e só a mensagem de aviso aparece.
- **Cartões mais baratos de desenhar.** Textos derivados (nome formatado,
  monograma, rótulo de estado) são calculados uma única vez por cartão, e o
  cartão é rasterizado antes da sombra.
- **Log interno com limite.** O log crescia durante toda a sessão; agora tem
  teto de 1.200 linhas, o que evita perda de memória em uso prolongado.

## 2. Download de patches sem erro intermitente

- **Nova tentativa automática.** Falhas de rede, timeout, HTTP 408/429/5xx e
  transferências truncadas são repetidas com espera progressiva (até 4
  tentativas) em vez de mostrar erro na primeira oscilação.
- **Renovação automática do link.** Se o servidor responder 401/403/404/410,
  ou se o pacote não abrir (token expirado / arquivo reenviado), o app busca o
  catálogo novamente e tenta de novo com o link novo — sem o cliente precisar
  fechar e abrir o app.
- **Validação de tamanho.** O app confere o tamanho recebido contra o
  `Content-Length` antes de publicar o pacote.
- **Gravação resiliente.** Se o iOS bloquear a escrita com a proteção máxima
  (aparelho bloqueado durante um download grande), o app tenta novamente com a
  classe de proteção que continua gravável após o primeiro desbloqueio. O
  conteúdo permanece cifrado com AES-GCM.
- **Fim do bug da chave de cache.** Quando o Keychain não podia ser lido
  (aparelho bloqueado, troca de assinatura), o app gerava uma chave nova e não
  a salvava — todo pacote baixado depois disso falhava na verificação final.
  Agora a falha é reportada e repetida, sem corromper o cache.
- **Mensagens específicas.** Em vez de "ERRO — NÃO FOI POSSÍVEL VALIDAR O
  DOWNLOAD", o cliente vê o motivo real (sem conexão, servidor indisponível,
  link expirado, arquivo corrompido, chave recusada, falha ao gravar).

## 3. Chave de acesso não desloga mais

- **Falha de rede não apaga mais a chave.** Este era o bug principal: a cada
  retorno ao app o código revalidava a chave e, em QUALQUER resposta diferente
  de "válida" — inclusive timeout, erro 500 ou uma página HTML de manutenção —
  apagava a chave do aparelho. Agora só uma recusa definitiva do servidor
  (HTTP 4xx com resposta JSON dizendo que a chave é inválida/expirada/revogada)
  remove a ativação.
- **Falha transitória mantém a sessão.** Sem internet, o app continua aberto,
  mostra "Sem conexão — sua chave continua ativa neste aparelho" e tenta de
  novo sozinho (1 min, 2 min, 4 min… até 10 min).
- **Espelho criptografado fora do Keychain.** O Keychain do iOS é vinculado ao
  certificado de assinatura: a cada nova assinatura/atualização o app perde
  acesso aos itens antigos e o cliente aparece "deslogado". A chave agora
  também é guardada num arquivo cifrado (AES-GCM), fora de backup e ligado ao
  aparelho, que sobrevive à troca de assinatura e é restaurado ao Keychain no
  próximo lançamento.
- **Chave nunca some por falha de verificação local.** Uma advertência de
  integridade do binário não apaga mais a ativação.
- **Datas "0000-00-00" tratadas como vitalícia.** Evita expirar por engano
  chaves sem data de término.
- **Tela de ativação já vem preenchida** com a chave salva, para o caso de o
  servidor ficar fora do ar por muito tempo.
- **Validação em segundo plano** não bloqueia a abertura do app.

## Versão

| Item | Valor |
| --- | --- |
| Versão | 5.0.14 |
| Build | 24 |
| Bundle ID | com.apple.mobile.MobileHouseArrest |
| Display name | GBOX IOS VIP |

## Valores para o painel (Config → Controle Remoto)

| Campo | Valor novo |
| --- | --- |
| Última versão liberada | 5.0.14 |
| Build liberado | 24 |
| Versão mínima permitida | 5.0.14 |
| Build mínimo permitido | 24 |
| Atualização obrigatória (enforced) | ligado |

Depois de compilar/assinar e publicar a IPA 5.0.14 (build 24), configure o painel GBOX em Config → Controle Remoto com esses valores. O arquivo `gbox-ipa-lock-5.0.14-build24.json` traz o payload correspondente; substitua `download_url` pela URL direta da IPA publicada antes de salvar.

O endpoint `GET https://uploads.gboxiosvip.com.br/api/v1/ipa_lock/?app_id=gbox`
deve responder com as configurações específicas deste app:

```json
{
  "active": false,
  "version_control": {
    "enforced": true,
    "latest_version": "5.0.14",
    "latest_build": "24",
    "minimum_version": "5.0.14",
    "minimum_build": "24",
    "message": "Uma nova versão é obrigatória. Atualize para continuar usando o aplicativo.",
    "download_url": "URL_DIRETA_DA_IPA_5_0_14_BUILD_24",
    "whatsapp_url": "https://whatsapp.com/channel/0029VbC4Nlc2ER6YstkeMR38"
  }
}
```

## Observação de build

Este pacote é o código-fonte do projeto Xcode. A compilação do `.ipa` exige
macOS com Xcode (GitHub Actions `macos` ou CodeMagic). Este ambiente de
trabalho é Linux e não possui Xcode nem o SDK do iOS, portanto o IPA precisa ser
gerado no pipeline antes de subir para o site.

Verificações de consistência executadas neste pacote:

- `python3 tools/validate_patch_security.py` — aprovado
- `python3 tools/validate_ipa_resources.py --source-only` — aprovado
- `Info.plist`, configuração Xcode e expectativa do CodeMagic — alinhados para 5.0.14 (24)

O `active: false` mantém desligado o bloqueio global do app; `version_control.enforced: true` com mínimo 5.0.14/24 é o que exige atualização para versões anteriores. Publicar o JSON sozinho não instala a IPA: o build final precisa ser compilado/assinado, enviado ao site e associado à URL direta acima.

Não foi possível compilar nem validar uma IPA neste ambiente Linux: o build
final deve ser executado no CodeMagic ou em macOS com Xcode.
