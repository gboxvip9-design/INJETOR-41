# Status do build de teste — somente patches remotos

Esta versão do app deve mostrar somente itens publicados no catálogo remoto do GBOX Patch Hub. Os dez arquivos de patch que vinham embutidos foram removidos do projeto, do target de recursos do Xcode e dos cartões locais da tela. Na primeira abertura, o app também apaga do cache os nomes conhecidos desses pacotes antigos; o cache dos downloads remotos, que usa nomes opacos, é preservado.

O app continua validando a licença na API antiga em `https://filza.gboxiosvip.com.br/admin/api/validar_key.php`. Para o catálogo, solicita `https://uploads.gboxiosvip.com.br/api/v1/catalog` com `X-Filza-Key` e `X-Filza-Device`. A mensagem exibida para HTTP 401 é genérica. Uma consulta pública sem chave ao catálogo retornou `401` com detalhe `active key required`, que é esperado sem credencial e não confirma o estado de uma chave específica.

O ZIP fornecido nesta sessão é o projeto iOS. Ele não contém `config.php` nem o código PHP do Patch Hub; portanto, a autorização da chave no servidor e o valor/uso de `bootstrap_secret` não podem ser ajustados a partir deste pacote. O segredo bootstrap não é enviado pelo app.

## Verificações feitas

- `python3 tools/validate_patch_security.py` — aprovado.
- `python3 tools/validate_ipa_resources.py --source-only` — aprovado; não há `.mfp` ou `.3105` local, nem referência de recursos no Xcode.
- O CodeMagic agora reprova qualquer IPA que contenha arquivos `.mfp` ou `.3105` embutidos.
- A compilação Swift/IPA não foi executada: este ambiente Linux não possui Xcode nem SDK do iOS.
