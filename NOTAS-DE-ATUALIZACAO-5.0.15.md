# GBOX IOS VIP — Versão 5.0.15 (build 25)

## Novidades

- Nova aba **Limpeza** fixa na navegação principal, separada da aba **Arquivos**.
- A tela da limpeza mostra o total medido, com a divisão entre caches de apps e arquivos temporários.
- Ação visível para selecionar todos os apps com dados encontrados e botão que informa o tamanho selecionado; limpeza continua precedida por confirmação.
- A varredura e a limpeza continuam restritas a `Library/Caches` e `tmp` nos contêineres de apps realmente acessíveis e validados.
- No gerenciador de arquivos, há ações visíveis de **Copiar** e **Colar**. Copiar abre a seleção de itens; Colar fica desativado até existir uma operação pendente. O destino da colagem é a pasta atualmente aberta.
- Preservados o acesso à pasta local Documentos, aos contêineres disponíveis, à seleção de arquivos e às demais ações já existentes.

## Limites e segurança

Esta versão não promete limpar todo o armazenamento do iPhone. Aplicativos iOS não têm acesso irrestrito a dados privados de outros apps ou do sistema. O número exibido representa somente dados encontrados nas pastas permitidas e acessíveis nessa execução. A limpeza não remove Documents, preferências, Keychain, fotos ou arquivos pessoais.

## Versão e distribuição

| Campo | Valor |
| --- | --- |
| Versão | 5.0.15 |
| Build | 25 |
| Bundle ID | com.apple.mobile.MobileHouseArrest |

O arquivo `gbox-ipa-lock-5.0.15-build25.json` contém o payload de controle de versão. Antes de publicar, substitua `download_url` pela URL direta da IPA e atualize o controle remoto somente depois de compilar, assinar e publicar a nova versão.

## Verificações

- `python3 tools/validate_patch_security.py` — aprovado, incluindo o novo escopo do limpador, as abas Arquivos/Limpeza e os botões Copiar/Colar.
- `python3 tools/validate_ipa_resources.py --source-only` — aprovado.
- A validação do `Info.plist`, JSON de atualização e strings localizadas passou.
- Testes de acesso/recuperação que exigem Swift não puderam ser executados: `swiftc` não está instalado neste ambiente.
- Build e assinatura do IPA não foram executados: é necessário Xcode em macOS ou o pipeline CodeMagic.
