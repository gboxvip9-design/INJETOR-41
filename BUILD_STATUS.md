# Status do projeto — 6.0.0 (build 29)

Versão configurada do app GBOX IOS VIP: **6.0.0 (build 29)**.

As consultas de política `/ipa_lock` e `/check_msg` continuam enviando `app_id=gbox`. O cliente Black Mods mantém seu cadastro/build próprios; este pacote não o contém nem o altera.

## Alterações desta atualização

- Ícone da tela inicial atualizado com a nova imagem da calculadora, em todas as variantes do catálogo iOS.
- A calculadora permanece na rota inicial desta versão; após sair dela, o fluxo segue para bloqueio, ativação ou conteúdo conforme o estado da licença.
- Abas, favoritos e pastas recentes do gerenciador de arquivos continuam persistidos localmente.

## Versão e pipeline

- `Info.plist`, configurações Debug/Release do Xcode, rótulo no app, auditoria local e CodeMagic apontam para **6.0.0 (29)**.
- O manifesto de distribuição `gbox-ipa-lock-5.0.17-build27.json` permanece desativado; sua versão e URL só devem mudar após publicar uma IPA assinada e confirmar o endereço direto.

## Verificação e distribuição

A auditoria `python3 tools/validate_patch_security.py`, a sintaxe do validador Python e a validação dos assets podem ser executadas no ambiente atual. A compilação e assinatura da IPA devem ser feitas no CodeMagic ou em macOS com Xcode; este ambiente não contém `xcodebuild` nem `swift`.
