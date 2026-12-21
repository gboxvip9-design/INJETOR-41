> **Relatório histórico de uma versão anterior.** Ele registra uma build que ainda incluía `OfficialPatches`. Essa integração foi removida na versão de teste somente remota; consulte `BUILD_STATUS.md` para o estado atual. As seções abaixo não descrevem o comportamento atual do app.

# Relatório — erro de archive no CodeMagic (GBOX IOS VIP)

## 1. O erro que apareceu

```
CpResource ... /GBOX IOS VIP.app/ff_max_original
error: The file "ff_max_original" couldn't be opened because there is no such file.

CpResource ... /GBOX IOS VIP.app/ff_normal_original
error: The file "ff_normal_original" couldn't be opened because there is no such file.

** ARCHIVE FAILED **
The following build commands failed:
	CpResource ... ff_max_original
	CpResource ... ff_normal_original
Step 7 script `Compilar archive sem assinatura` exited with status code 65
```

Foram **dois** erros, não um: `ff_max_original` e `ff_normal_original`.

## 2. Por que aconteceu

O projeto Xcode declarava dois arquivos na fase **Copy Bundle Resources**:

| Arquivo no projeto | Caminho esperado | Existe no repositório? |
|---|---|---|
| `ff_normal_original` | `ThreeOneOSFive/Originals/ff_normal_original` | **Não** |
| `ff_max_original` | `ThreeOneOSFive/Originals/ff_max_original` | **Não** |

A pasta `ThreeOneOSFive/Originals/` simplesmente **não existe** no pacote enviado.
O `.gitignore` também não a exclui, ou seja: os arquivos nunca foram versionados
(ou foram perdidos em algum reempacotamento anterior do projeto).

O `CpResource` é a etapa que copia recursos para dentro do `.app`. Diferente de
avisos, **recurso declarado nessa fase e ausente no disco é erro fatal** — o Xcode
não tenta seguir sem o arquivo. Por isso o archive parou em 6 segundos, antes de
compilar Swift.

Importante: esses dois arquivos **não são gerados pelo build**. Eles são os
"originais de segurança" (arquivos `assetindexer...` extraídos do container dos
jogos Free Fire Normal e Free Fire MAX), usados pela função *restaurar originais*.
Sem eles no repositório, o Xcode nunca vai conseguir copiá-los.

## 3. O que foi corrigido

### 3.1 Os originais deixaram de ser obrigatórios (`project.pbxproj`)

- As duas entradas foram removidas da fase `Resources` (era o que gerava o `CpResource` fatal).
- As referências de arquivo continuam no projeto, apenas como opcionais.
- Foi criada a fase de build **`Copy Originals opcionais`**, executada depois de `Resources`,
  que faz a cópia manualmente:

```sh
set -eu
ORIGINALS_DIR="${SRCROOT}/ThreeOneOSFive/Originals"
DEST_DIR="${TARGET_BUILD_DIR}/${CONTENTS_FOLDER_PATH}"
mkdir -p "${DEST_DIR}"
missing=""
for name in ff_normal_original ff_max_original; do
  if [ -s "${ORIGINALS_DIR}/${name}" ]; then
    cp -f "${ORIGINALS_DIR}/${name}" "${DEST_DIR}/${name}"
    echo "note: original empacotado: ${name}"
  else
    missing="${missing} ${name}"
    echo "warning: original ausente ou vazio: ${ORIGINALS_DIR}/${name} (nao sera empacotado)"
  fi
done
if [ -n "${missing}" ]; then
  echo "warning: originais ausentes:${missing}. A restauracao direta de originais fica desativada ate os arquivos serem colocados em ThreeOneOSFive/Originals/."
fi
exit 0
```

Resultado: **com** os arquivos, eles entram no `.app` normalmente; **sem** os arquivos,
o build conclui e apenas registra um aviso no log.

### 3.2 Proteção contra arquivo inválido (`FixedGameOriginalStore.swift`)

Antes, o app lia o recurso sem validar nada:

```swift
return try? Data(contentsOf: url, options: .mappedIfSafe)
```

Agora existe `bundledData(resourceName:)`, que rejeita arquivo ausente, vazio (0 byte)
ou ilegível. Isso evita que um placeholder vazio seja gravado por cima do arquivo real
do jogo durante a restauração — que corromperia o Free Fire no aparelho.

### 3.3 Pasta `Originals` versionada

Foi criada `ThreeOneOSFive/Originals/LEIA-ME.txt` explicando exatamente onde e como
colocar os dois arquivos. Assim a pasta passa a existir no Git e o caminho fica óbvio.

## 4. Como reativar a restauração de originais (opcional)

1. Obtenha os dois arquivos originais do jogo (os mesmos que já eram usados antes).
2. Coloque exatamente com estes nomes:

```
ThreeOneOSFive/Originals/ff_normal_original
ThreeOneOSFive/Originals/ff_max_original
```

3. Faça commit. No próximo build o log mostrará:

```
note: original empacotado: ff_normal_original
note: original empacotado: ff_max_original
```

Nunca envie arquivo de 0 byte ou "de mentira": o app valida e recusa o conteúdo.

## 5. Validações executadas aqui

| Validação | Resultado |
|---|---|
| `project.pbxproj` parseado por parser de Xcode Project (pbxproj/openstep) | OK — 119 referências, nenhuma referência quebrada nova |
| Fase `Resources` sem os dois originais | OK |
| Fase `Copy Originals opcionais` registrada no target, script desescapado corretamente | OK |
| Script testado em 3 cenários (sem arquivo / com arquivo / arquivo vazio) | OK — sempre `exit 0`, copiando só quando válido |
| `python3 tools/validate_ipa_resources.py --source-only` | OK — 10 patches MFSP1 + mídias |
| `python3 tools/validate_patch_security.py` | OK — todas as auditorias passaram |
| Identidade `com.apple.mobile.MobileHouseArrest` / `GBOX IOS VIP` / `5.0.11` / `19` | Confere com as variáveis do `codemagic.yaml` |
| `ENABLE_USER_SCRIPT_SANDBOXING = NO` nas 4 configurações | OK — a nova fase de script pode escrever no bundle |

A compilação Swift/ObjC real só pode ser feita no macOS/CodeMagic: este ambiente é
Linux e não possui Xcode nem o SDK do iOS.

## 6. Observações (não bloqueiam o build)

1. **IDs órfãos na fase de Resources.** Existem 35 identificadores
   (`3105Q201`…`3105Q220`, `3105P201`…`3105P216`) listados na fase `Resources` que não
   possuem definição `PBXBuildFile`. O Xcode simplesmente os ignora. Efeito prático:
   `ActivationBackground.png`, `REALExternalMark.png`, `libstate.dylib` e as
   `Localizable.strings` de `en`/`es` **não entram na IPA** (as de `vi` e `zh-Hans` entram).
   Nada no código depende deles para funcionar — a checagem `AntiCrack` desses dois PNGs
   é apenas telemetria e não bloqueia o app —, mas se você quiser esses arquivos no
   pacote, é preciso recriar as entradas corretas na fase `Resources`.

2. **Warnings de "Skipping duplicate build file".** A fase `Sources` lista vários
   arquivos mais de uma vez (o mesmo ID aparece com e sem comentário). São ~60 duplicatas.
   O Xcode usa a primeira ocorrência e segue; é só ruído no log, sem impacto no build.
   Não mexi nisso para não arriscar a lista de compilação.

3. **`AirliftFFI.xcframework`** continua sendo gerado no build pelo Rust
   (`AirliftFFI/build-ios-device.sh`) — não é versionado, e isso está correto.

## 7. Arquivos alterados

```
ThreeOneOSFive.xcodeproj/project.pbxproj        (fase Resources + nova fase de script)
ThreeOneOSFive/helpers/FixedGameOriginalStore.swift   (validação de conteúdo)
ThreeOneOSFive/Originals/LEIA-ME.txt            (novo)
BUILD_STATUS.md                                 (seção com a correção)
RELATORIO-CORRECAO-ERRO.md                      (este relatório)
```

## 8. Segundo erro — build 2 (validação `OfficialPatches ausente na IPA`)

O log seguinte confirma que o problema dos arquivos `ff_*_original` foi resolvido:
o archive terminou, e a falha ocorreu só no step 8, **Verificar identidade do
aplicativo**. Bundle ID, nome, versão e build passaram. O script parou ao procurar
`$APP_PATH/Resources/OfficialPatches`.

### Causa

No `project.pbxproj`, `OfficialPatches` é um `PBXFileReference` do tipo `folder`,
colocado na fase `Resources`. No bundle iOS, uma pasta-referência copiada por
`PBXResourcesBuildPhase` vai para a raiz do diretório de recursos, então o caminho
normal é:

```
GBOX IOS VIP.app/OfficialPatches/
```

O Xcode não replica obrigatoriamente o diretório original `Resources/` dentro do
bundle. O código do app já tenta carregar primeiro `Resources/OfficialPatches` e
faz fallback para `OfficialPatches` na raiz. Portanto, a falha relatada é do teste
do CI, que verificava apenas o caminho aninhado — não evidência de falha na
compilação ou de patches ausentes no source.

### Correção aplicada

- `codemagic.yaml`: procurar `OfficialPatches` na raiz do `.app` e, como fallback,
  em `Resources/OfficialPatches`. Em caso de ausência real, o erro agora lista as
  pastas encontradas no bundle.
- `tools/validate_ipa_resources.py`: validar patches em qualquer um dos dois
  layouts. A leitura acontece enquanto o arquivo ZIP da IPA está aberto.

Testei o validador com dois arquivos IPA sintéticos: um com os patches na raiz do
bundle (layout usado normalmente pelo Xcode) e outro em `Resources/OfficialPatches`.
Os dois passaram, reconhecendo os oito contêineres MFSP1.

### O que enviar ao GitHub

Substitua no repositório existente os dois arquivos `codemagic.yaml` (raiz) e
`tools/validate_ipa_resources.py`. Depois faça commit na `main` e rode novo build.
Não precisa criar projeto/repositório novo nem alterar o `project.pbxproj` novamente.
