# Le Transporteur VIP — Résumé du projet

> Document de synthèse rédigé à partir de l'analyse du code source (23/11/2026).
> Le cahier des charges complet se trouve dans `docs/CDC_Le_Transporteur_VIP_App.md`.

---

## 1. En une phrase

**Le Transporteur VIP** est une application web (installable sur mobile, PWA) qui permet de **réserver et payer en ligne des trajets VIP entre Cotonou (Bénin) et Lomé (Togo)**, et qui sert en même temps de **back-office complet** pour exploiter l'activité : véhicules, chauffeurs, départs du jour, paiements, avis clients, fidélité, partenaires et statistiques.

Ce n'est pas un simple formulaire de réservation : c'est un petit « système d'exploitation » pour une entreprise de transport premium transfrontalier.

---

## 2. Le métier en bref

| Élément | Règle actuelle |
|---|---|
| Trajets | Cotonou → Lomé et Lomé → Cotonou |
| Horaires (dans le code) | Semaine : 07:00 et 15:00 · Dimanche : 10:00 et 14:00 (configurables en base via `departure_times`) |
| Capacité | **3 passagers max par véhicule** (contrainte en base). Le nombre de places du créneau dépend du nombre de véhicules actifs |
| Formule **Covoiturage VIP** | Place individuelle, ~10 000 FCFA, prix recalculé et imposé côté serveur |
| Formule **Privatisation VIP** | Véhicule entier (1 à 3 passagers), prix par véhicule, minimum 35 000 FCFA (abaissé de 40 000 en v35) |
| Lieux d'embarquement | Points fixes géolocalisés (Gbedjrominde, Godomey, CIM Togo, Dekon…), ou lieu personnalisé pour la privatisation |
| Paiement | Kkiapay (Mobile Money / carte) + preuve de paiement téléversée, validée par l'admin |
| Blocage de place | Une réservation non payée bloque la place **15 minutes**, puis expire automatiquement |
| Options | Bagages, colis (tarif par catégorie + supplément fragile), collation (crêpe sucrée/salée, café/thé), hébergement, visa, carte jaune |

---

## 3. Les utilisateurs et leurs espaces

| Utilisateur | URL | Ce qu'il peut faire |
|---|---|---|
| **Client** (sans compte) | `/`, `/reserver`, `/privatisation` | Réserver en 5 étapes (trajet → voyageur → options → collation → récapitulatif), payer, téléverser sa preuve |
| | `/confirmation/:reference` | Voir le statut, le compte à rebours de paiement, télécharger son **billet PDF avec QR code** |
| | `/statut` | Retrouver sa réservation par référence (`TVIP-XXXXXXXX`) |
| | `/noter/:reference`, `/avis` | Noter le chauffeur et le service, lire les avis publics |
| **Administrateur** (`super_admin`, `admin`) | `/admin` | Accès complet au back-office |
| **Agent opérationnel** (`agent`) | `/admin` | Accès limité : réservations, hébergement, tableau de bord |
| **Chauffeur** | `/chauffeur/:token` | Accès par lien secret (sans mot de passe) : voir ses voyages et passagers, scanner les billets, signer le manifeste, confirmer le véhicule, déclarer départ/arrivée/incident, partager sa position, voir ses gains |
| **Agent commercial** | `/agent/:token` | Portail de suivi de ses ventes/statistiques |
| **Partenaire hébergement** | `/partenaire/:token` | Voir ses statistiques et commissions, déposer des documents |

Pages informatives : `/contact`, `/faq`, `/conditions`, `/confidentialite`, `/cookies`.

L'interface est **bilingue français / anglais** (`src/lib/i18n.ts`) avec thème clair/sombre.

---

## 4. Le back-office (`/admin`)

Panneaux disponibles selon le rôle (matrice dans `src/lib/permissions.ts`) :

- **Tableau de bord** — chiffres clés, graphiques (Recharts)
- **Réservations** — liste, validation/rejet des paiements, actions groupées, export
- **Remboursements**
- **Véhicules** — flotte, prix de privatisation
- **Chauffeurs** — fiches, liens d'accès, disponibilités
- **Dispatch** — affectation chauffeur + véhicule aux départs, confirmation du véhicule réellement utilisé
- **Jours de service** — ouvrir/fermer un jour ou un sens de trajet
- **Coupons** — codes promo / fidélité
- **Incidents** — signalements des chauffeurs
- **Revenus** — ventilation du chiffre d'affaires
- **Avis** — modération des notes et commentaires
- **Conformité** — rapports RGPD-like (export / anonymisation des données)
- **Sessions** — sessions admin actives, révocation
- **Paramètres** — zones de trajet, horaires, tarifs colis, modèles WhatsApp, etc.

Sécurité admin : connexion Supabase Auth, mots de passe robustes (12 caractères min, `zxcvbn`), historique des mots de passe, limitation des tentatives, déconnexion automatique après inactivité.

---

## 5. Architecture technique

```
┌──────────────────────────┐        ┌────────────────────────────────────┐
│  Frontend (SPA / PWA)    │        │  Supabase (backend hébergé)         │
│  React 19 + TypeScript   │ ─────► │  • PostgreSQL + RLS (≈40 tables)    │
│  Vite 7, Tailwind 4      │  SDK   │  • ≈80 fonctions RPC (PL/pgSQL)     │
│  shadcn/ui (Radix)       │        │  • Auth (admins)                    │
│  React Router 7          │        │  • Storage (pièces d'identité,      │
│  react-hook-form + zod   │        │    preuves, documents partenaires)  │
│  jsPDF, qrcode, jsQR     │        │  • pg_cron (expiration / 5 min)     │
└──────────────────────────┘        │  • Edge Functions (Deno)            │
                                    └───────────────┬────────────────────┘
                                                    │
                          ┌─────────────────────────┼──────────────────┐
                          ▼                         ▼                  ▼
                    Kkiapay (webhook)        Resend (e-mails)     WhatsApp (liens)
```

**Point clé :** presque toute la logique métier critique (capacité, prix, expiration, droits) est **dans la base de données** (triggers et fonctions SQL), pas dans le navigateur. Le frontend ne fait qu'appeler ces fonctions. C'est ce qui empêche un client de tricher sur le prix ou de surréserver.

### Edge Functions (`supabase/functions/`)

| Fonction | Rôle |
|---|---|
| `kkiapay-webhook` | Reçoit la notification de paiement Kkiapay (protégée par secret partagé) et confirme la réservation |
| `send-email` | Envoi d'e-mails via Resend (confirmation, rappel, invitation à noter) |
| `send-reminders` | Rappel la veille du départ |
| `send-rating-invites` | Invitations à noter après le voyage |
| `expire-bookings` | Passe en `expired` les réservations non payées |

### Cycle de vie d'une réservation

```
pending_payment ──(preuve envoyée)──► payment_initiated ──(validée)──► confirmed ──► completed
      │ 15 min sans preuve                    │ rejetée                    │
      ▼                                       ▼                            ├──► no_show
   expired                                 rejected                        └──► cancelled
```

---

## 6. Organisation des fichiers

```
letransporteur/
├── docs/CDC_Le_Transporteur_VIP_App.md   Cahier des charges (≈1 750 lignes)
├── public/                               Logos, manifest PWA, service worker
├── src/
│   ├── App.tsx                           Routes de l'application
│   ├── pages/                            Une page par écran (reserve.tsx = tunnel de réservation)
│   │   └── admin/                        Panneaux du back-office
│   ├── components/                       Header, carte, fonctions chauffeur, ui/ (shadcn)
│   ├── lib/
│   │   ├── supabase.ts                   Client Supabase + constantes métier (prix, horaires, WhatsApp)
│   │   ├── permissions.ts                Matrice des rôles
│   │   ├── security.ts                   Politique de mots de passe
│   │   ├── ticket.ts                     Génération du billet PDF + QR
│   │   ├── i18n.ts                       Traductions FR/EN
│   │   └── timezone.ts                   Gestion du fuseau (Afrique de l'Ouest)
│   └── hooks/                            Déconnexion sur inactivité, détection mobile
├── supabase/
│   ├── migrations/                       ≈75 migrations SQL versionnées (v1 → v46)
│   └── functions/                        Edge Functions Deno
└── dev/                                  Brouillons SQL de travail (non utilisés en prod)
```

Le projet a été initié avec **Bolt.new** (dossier `.bolt/`, nom de package `shadcn-ui-template`).

---

## 7. Lancer le projet en local

Prérequis : Node.js 20+.

```bash
npm install
npm run dev        # serveur de développement Vite
npm run build      # vérification TypeScript + build de production dans dist/
```

Variables nécessaires dans `.env` : `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY` (frontend) ; les Edge Functions utilisent en plus `SUPABASE_SERVICE_ROLE_KEY`, la clé Resend et le secret du webhook Kkiapay (à configurer dans Supabase).

---

## 8. Historique d'évolution (d'après les migrations)

| Période | Évolutions principales |
|---|---|
| Mai 2026 (v1–v17) | Schéma initial, audit, coupons, portail chauffeur, agents/partenaires, billets et notes, dispatch, privatisation vs covoiturage |
| Mai 2026 (v18–v27) | Dispatch piloté par les réservations, gros chantier sécurité (RLS, droits d'exécution des fonctions), annulation en cascade aller/retour |
| Juil.–Août 2026 (v28–v34) | Privatisation par véhicule avec lieu personnalisé, prix imposé côté serveur, zones de trajet, modèles WhatsApp |
| Sept. 2026 (v35–v41) | Tarifs colis par catégorie, capacité par créneau, fermeture par sens, durcissement sécurité, cycle de fin de voyage |
| Nov. 2026 (v42–v46) | Garde atomique sur les places (anti-surréservation), blocage 15 min + expiration auto, stats partenaires sur réservations confirmées uniquement |

---

## 9. Points d'attention relevés

1. ~~**Secrets dans `.env` non ignoré**~~ — corrigé le 02/12/2026 : `.env` ajouté au `.gitignore`, modèle `.env.example` créé. Reste à faire tourner la clé Resend si elle a été partagée.
2. **Horaires en dur** (07:00 / 15:00) dans le frontend, différents du cahier des charges (07h / 16h) ; la source de vérité devrait être la table `departure_times`. (Le minimum de privatisation, 35 000 FCFA, est cohérent entre frontend et base depuis la migration v35.)
3. **Expéditeur e-mail de test** — `send-email` utilise `onboarding@resend.dev` ; il faut un domaine vérifié (ex. `letransporteurvip.com`) pour la production.
4. ~~**Projet non versionné**~~ — dépôt Git initialisé le 02/12/2026.
5. **Dossier `dev/`** — scripts SQL de travail redondants avec les migrations ; à archiver ou supprimer pour éviter la confusion.
6. **Pas de tests automatisés** dans le dépôt.

---

## 10. Pour aller plus loin

- Lire le cahier des charges : `docs/CDC_Le_Transporteur_VIP_App.md`
- Comprendre le tunnel de réservation : `src/pages/reserve.tsx`
- Comprendre les règles de capacité : migrations `v28`, `v42` et `v45` dans `supabase/migrations/`
- Comprendre les droits : `src/lib/permissions.ts` + migrations `v21` à `v25`
