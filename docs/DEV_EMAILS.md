# Tester les e-mails en local avec Mailpit

En développement, les e-mails (confirmation, rappel, invitation à noter) ne doivent
pas partir chez de vrais clients. Mailpit les capture et les affiche dans une page web.

## Prérequis

- Docker (Docker Desktop + WSL2 sous Windows, ou Docker Engine sous Linux)
- Supabase CLI (`npm i -g supabase` ou voir https://supabase.com/docs/guides/cli)

## Mise en route

```bash
# 1. Lancer Mailpit
docker compose up -d
# → interface : http://localhost:8025

# 2. Configurer les fonctions
cp supabase/functions/.env.example supabase/functions/.env

# 3. Lancer les Edge Functions en local
supabase start                     # stack Supabase locale (Docker)
supabase functions serve --env-file supabase/functions/.env
```

## Envoyer un mail de test

```bash
curl -X POST http://localhost:54321/functions/v1/send-email \
  -H "Authorization: Bearer <SERVICE_ROLE_KEY affichée par supabase start>" \
  -H "Content-Type: application/json" \
  -d '{"template":"custom","to":"client@test.local","subject":"Test","html":"<h1>Bonjour</h1>"}'
```

Le mail apparaît dans http://localhost:8025. Il est aussi journalisé dans la table
`notifications` comme en production.

Pour tester un vrai gabarit (`confirmation`, `reminder`, `rating_invite`), passer
`"booking_reference": "TVIP-XXXXXXXX"` d'une réservation existante en base locale.

## Comment ça marche

`supabase/functions/send-email/index.ts` lit `EMAIL_TRANSPORT` :

| Valeur | Effet |
|---|---|
| `resend` (défaut) | Envoi réel via l'API Resend — **production** |
| `mailpit` | Envoi vers l'API HTTP de Mailpit (`MAILPIT_URL/api/v1/send`) — **dev** |

En production, ne pas définir `EMAIL_TRANSPORT` (ou le mettre à `resend`).

## Sous Linux

`host.docker.internal` n'existe pas par défaut sous Linux. Deux options :
- utiliser l'IP du pont Docker : `MAILPIT_URL=http://172.17.0.1:8025`
- ou ajouter `--add-host=host.docker.internal:host-gateway` à la configuration Docker.
