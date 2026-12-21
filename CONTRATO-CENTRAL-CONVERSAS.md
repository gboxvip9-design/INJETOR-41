# Contrato da Central de Conversas

A aplicação iOS continua usando o mesmo `apiBaseURL` de `FilzaLicense` (`https://uploads.gboxiosvip.com.br/api/v1`) e os mesmos headers de autenticação do Chat Global. O backend administrativo deve publicar as rotas abaixo no mesmo serviço; não é necessário criar outro backend.

## Rotas

- `GET /conversations` — retorna `{ "conversations": [...], "profile": {...} }`. Cada conversa aceita `id`, `title`, `username`, `displayName`/`display_name`, `avatarUrl`/`avatar_url`, `preview`, `updatedAt`, `unreadCount`, `pinned` e `isGlobal`.
- `GET /users/search?q=` — busca por nome ou `@username`; aceita resposta como array de pessoas ou `{ "users": [...] }`. Pessoa: `username`, `displayName`/`display_name` e `avatarUrl`/`avatar_url`.
- `POST /conversations` — cria ou recupera conversa privada; corpo `{ "username": "..." }`; retorna `{ "id": "..." }`.
- `GET /conversations/{id}` — retorna `{ "conversation": {...}, "messages": [...] }`.
- `POST /conversations/{id}/messages` — envia texto; corpo `{ "text": "...", "reply_to_id": "..." | null }`.
- `DELETE /conversations/{id}/messages/{messageId}` — exclusão lógica para o autor.
- `POST /conversations/{id}/messages/{messageId}/reactions` — alterna reação; corpo `{ "emoji": "👍" }`.
- `POST /conversations/{id}/messages/{messageId}/reports` — denúncia; corpo opcional com motivo.
- `PUT /profile` — atualiza o perfil único; corpo `{ "display_name": "...", "username": "..." }`. `username` deve ser único e validado no servidor.

## Mensagem

A mensagem deve conter `id`, `senderUsername` (ou `sender`/`username`), `text`, `createdAt`, `deliveredAt`, `readAt`, `replyToId`, `replyText`, `reactions`, `isMine` e `deletedAt`. Datas aceitam o formato já usado no Chat Global: `yyyy-MM-dd HH:mm:ss` em UTC.

## Regras de produto

O Chat Global continua em `/global-chat` e fica fixado no topo da central, mas não abre automaticamente ao entrar na aba. Na lista privada, `preview` deve ser a mensagem mais recente e `unreadCount` deve contar apenas mensagens recebidas ainda não lidas pelo destinatário. A conversa deve fornecer `avatarUrl` ou `avatar_url` para exibir a foto do outro participante. Abrir `GET /conversations/{id}` marca as mensagens recebidas como lidas no servidor. Chat Global e conversas privadas devem usar a mesma identidade de perfil, moderação, rate limit, estados de entrega/leitura e trilha administrativa. O cliente atualiza a lista a cada 5 segundos e a conversa aberta a cada 4 segundos; o servidor deve aceitar repetição segura das requisições.

## Compatibilidade

As rotas antigas do Chat Global não foram removidas. Se as rotas privadas ainda não estiverem disponíveis, a aba continua exibindo o Chat Global e o cliente apresenta a falha de sincronização sem afetar licença, patches, Feedbacks ou Referências.
