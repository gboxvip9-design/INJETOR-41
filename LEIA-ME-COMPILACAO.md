# Projeto completo Filza / Patch Hub — fontes atualizados

Este pacote contém o projeto-fonte completo do app, com o catálogo remoto do GBOX Patch Hub, e mantém a árvore de pastas do Xcode. O backend Telegram foi deixado de fora: não participa da compilação nem do novo fluxo de patches. Não inclui IPA assinada.

## Compilar em macOS

1. Extraia o ZIP e abra o Terminal na pasta raiz do projeto.
2. Tenha Xcode com SDK iOS, command-line tools e Rust (`rustup`/`cargo`) instalados. A geração do framework AirliftFFI pode precisar baixar crates Rust.
3. Gere o framework iOS antes de abrir/compilar o app:

   ```sh
   bash AirliftFFI/build-ios-device.sh
   ```

4. Para criar um archive/IPA sem assinatura, rode:

   ```sh
   bash build_unsigned.sh
   ```

   Esse script executa as auditorias do projeto, compila o scheme `Filza Bypass External` em Release e grava a IPA sem assinatura em `build/Filza-External-V1000-unsigned.ipa`.

5. Para instalar em dispositivos, assine e faça provisioning no Xcode ou em um fluxo CodeMagic usando o time/certificados do proprietário. Nenhum certificado ou perfil de provisionamento foi incluído.

O app continua validando licença pela API antiga e usa o Patch Hub somente para catálogo e downloads `FPT1`. Os patches são exclusivamente remotos: publique no painel um arquivo individual `.3105` válido; não embuta patches antigos na IPA. O ZIP do site é entregue separadamente.

A auditoria estática passou no Linux. Não foi possível executar `xcodebuild` nem produzir/assinar a IPA neste ambiente Linux; a compilação final precisa ser feita em macOS/CodeMagic.
