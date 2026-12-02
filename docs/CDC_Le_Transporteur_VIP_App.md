# CAHIER DES CHARGES COMPLET — LE TRANSPORTEUR VIP

## Plateforme de réservation, paiement, exploitation, notation et fidélisation

**Trajets Cotonou 🇧🇯 ↔ Lomé 🇹🇬**

---

# 1. Verdict

[FAIT] Le projet consiste à développer une plateforme permettant de gérer les réservations VIP entre **Cotonou et Lomé**, avec paiement sécurisé, limitation automatique des places, gestion des chauffeurs, véhicules, documents, bagages, collation, hébergement, notation client et fidélité.

[INFÉRENCE] Le produit ne doit pas être traité comme un simple formulaire. Il doit être conçu comme un **mini-système d’exploitation métier** pour une activité de transport premium transfrontalier.

[CONFIANCE : HAUTE]
Ce qui ferait changer ce verdict : si le client voulait uniquement collecter des demandes WhatsApp sans automatisation de paiement, de disponibilité ni de suivi opérationnel.

---

# 2. Hypothèses critiques

## Hypothèse 1 — Capacité de départ volontairement limitée

[FAIT] Pour le début, le client souhaite limiter les voyageurs à **6 par jour**, soit :

| Trajet         | Heure |    Capacité |
| -------------- | ----: | ----------: |
| Cotonou → Lomé | 07h00 | 3 voyageurs |
| Lomé → Cotonou | 16h00 | 3 voyageurs |

[INFÉRENCE] La disponibilité doit être calculée par **date + sens du trajet + heure + nombre de places payées**.

Si cette hypothèse change : le système devra permettre plusieurs véhicules par créneau ou une capacité variable selon le véhicule.

---

## Hypothèse 2 — Une réservation n’est confirmée qu’après paiement

[FAIT] Le client veut que la réservation soit confirmée uniquement après paiement.

[INFÉRENCE] Une demande non payée ne doit pas bloquer durablement une place.

Si cette hypothèse change : il faudra prévoir un système de réservation temporaire avec risque de faux remplissage.

---

## Hypothèse 3 — Paiement local et international

[FAIT] Un lien de paiement Kkiapay existe déjà :
`https://direct.kkiapay.me/42362/ticket-le-transporteur-vip-C4qrszIzt`

[FAIT] Le service doit être mis à jour pour permettre le paiement par **carte Visa**, notamment pour les étrangers.

[INFÉRENCE] Le système doit clairement distinguer : demande de réservation, paiement initié, paiement confirmé, réservation confirmée.

---

## Hypothèse 4 — Les points d’embarquement sont fixes et géolocalisés

[FAIT] Les lieux d’embarquement sont connus et associés à des liens Google Maps.

[INFÉRENCE] Les lieux doivent être enregistrés comme des données administrables, pas comme de simples textes libres.

---

## Hypothèse 5 — Chauffeurs et véhicules doivent produire des statistiques

[FAIT] Le client souhaite cocher le véhicule pris pour le voyage du jour afin d’avoir des statistiques par voiture.

[FAIT] Le client souhaite que les voyageurs puissent noter les chauffeurs et le service général.

[INFÉRENCE] Chaque voyage doit produire des données fiables : chauffeur, véhicule réel utilisé, passagers, revenus, notes, incidents.

---

# 3. Objectif général du logiciel

La plateforme doit permettre à **LE TRANSPORTEUR VIP** de gérer de bout en bout :

1. les réservations entre Cotonou et Lomé ;
2. le paiement sécurisé ;
3. la disponibilité automatique des places ;
4. les informations client ;
5. les documents obligatoires ;
6. les bagages et colis ;
7. la collation à bord ;
8. les demandes d’hébergement ;
9. les véhicules disponibles ;
10. les chauffeurs ;
11. les voyages du jour ;
12. les notes client ;
13. la fidélité ;
14. les statistiques commerciales et opérationnelles ;
15. la sécurité des données.

---

# 4. Périmètre fonctionnel

## 4.1 Espace client

Le client doit pouvoir :

* choisir une formule ;
* choisir un trajet ;
* choisir une date ;
* choisir un lieu d’embarquement ;
* renseigner ses informations personnelles ;
* télécharger une pièce d’identité ;
* indiquer s’il a besoin d’un visa ;
* indiquer s’il possède la carte jaune ;
* renseigner ses bagages ;
* choisir sa collation ;
* faire une demande d’hébergement ;
* payer via le lien sécurisé ;
* payer par carte Visa si disponible ;
* téléverser une preuve de paiement si nécessaire ;
* recevoir une confirmation ;
* recevoir le lien Google Maps du lieu d’embarquement ;
* noter le chauffeur ;
* noter le service général ;
* cumuler des voyages pour la fidélité.

---

## 4.2 Back-office administrateur

L’administrateur doit pouvoir :

* voir toutes les réservations ;
* valider ou rejeter les paiements ;
* voir les preuves de paiement ;
* suivre les disponibilités par date ;
* bloquer ou ouvrir un créneau ;
* affecter un chauffeur ;
* affecter un véhicule ;
* confirmer le véhicule réellement utilisé ;
* gérer les lieux d’embarquement ;
* gérer les véhicules ;
* gérer les chauffeurs ;
* consulter les notes ;
* consulter les statistiques ;
* gérer les coupons de fidélité ;
* gérer les demandes d’hébergement ;
* gérer les documents client ;
* exporter les données utiles.

---

## 4.3 Espace chauffeur

Le chauffeur doit pouvoir :

* voir les voyages qui lui sont assignés ;
* voir la liste des passagers ;
* voir les lieux d’embarquement ;
* voir les contacts nécessaires ;
* confirmer le véhicule utilisé ;
* signaler le départ ;
* signaler l’arrivée ;
* déclarer un incident ;
* voir éventuellement sa note moyenne, si autorisé par l’administrateur.

---

# 5. Rôles utilisateurs

## 5.1 Client

Droits :

* créer une réservation ;
* payer ;
* téléverser ses documents ;
* consulter le statut de sa réservation ;
* recevoir les détails du voyage ;
* noter après le voyage ;
* utiliser un coupon fidélité.

---

## 5.2 Administrateur principal

Droits :

* accès total ;
* gestion des utilisateurs ;
* gestion des prix ;
* gestion des véhicules ;
* gestion des chauffeurs ;
* gestion des réservations ;
* gestion des paiements ;
* gestion des coupons ;
* accès aux statistiques ;
* validation manuelle des paiements ;
* suppression ou désactivation selon règles internes.

---

## 5.3 Agent opérationnel

Droits :

* consulter les réservations ;
* vérifier les documents ;
* contacter les clients ;
* affecter un chauffeur ;
* affecter un véhicule ;
* vérifier les paiements ;
* traiter les demandes d’hébergement.

Restrictions :

* ne doit pas modifier les tarifs ;
* ne doit pas supprimer les historiques ;
* ne doit pas accéder aux paramètres critiques ;
* ne doit pas modifier les règles de sécurité.

---

## 5.4 Chauffeur

Droits :

* consulter ses voyages ;
* voir les informations utiles des passagers ;
* confirmer le véhicule utilisé ;
* déclarer départ, arrivée, incident.

Restrictions :

* ne doit pas voir les paiements détaillés ;
* ne doit pas voir les documents d’identité complets sauf nécessité opérationnelle ;
* ne doit pas modifier les réservations.

---

# 6. Formules de voyage

## 6.1 Covoiturage VIP

Prix :

* **10 000 FCFA / personne**

Capacité :

* **3 passagers maximum par créneau**

Règles :

* le client réserve une place ;
* la place n’est confirmée qu’après paiement validé ;
* lorsque les 3 places sont payées, le créneau devient complet ;
* le système propose automatiquement la prochaine date disponible.

---

## 6.2 Privatisation VIP

Prix :

* **à partir de 40 000 FCFA**

Règles :

* le client réserve le véhicule entier ;
* le véhicule est attribué selon disponibilité ;
* le choix du véhicule est une préférence, pas une garantie automatique ;
* l’administrateur confirme le véhicule final ;
* une privatisation confirmée bloque le véhicule concerné pour le créneau.

Mention obligatoire :

> Véhicule selon disponibilité.

---

# 7. Trajets, horaires et lieux d’embarquement

## 7.1 Trajet Cotonou → Lomé

Heure de départ :

* **07h00**

Capacité initiale :

* **3 voyageurs**

Lieux d’embarquement :

### 1. Gbedjrominde

Lien Google Maps :

`https://maps.app.goo.gl/XdytipQkjoZwaUNYA`

### 2. Pharmacie St Paul, CEG Godomey

Lien Google Maps :

`https://maps.app.goo.gl/hHcu17cDXrR7Ae7r7`

---

## 7.2 Trajet Lomé → Cotonou

Heure de départ :

* **16h00**

Capacité initiale :

* **3 voyageurs**

Lieux d’embarquement :

### 1. CIM Togo

Lien Google Maps :

`https://maps.app.goo.gl/8vuLWYC8evJ7sfqw9`

### 2. Dekon — Festival des Glaces

Lien Google Maps :

`https://maps.app.goo.gl/ZRWZ941TkT6zTEty9`

---

## 7.3 Règles de gestion des lieux

Chaque lieu d’embarquement doit avoir :

* nom du lieu ;
* ville ;
* pays ;
* sens du trajet ;
* lien Google Maps ;
* statut actif / inactif ;
* instructions complémentaires ;
* ordre d’affichage ;
* heure recommandée d’arrivée ;
* commentaire interne.

[INFÉRENCE] Les lieux doivent être administrables dans le back-office pour éviter d’avoir à modifier le code à chaque changement opérationnel.

---

# 8. Gestion de disponibilité

## 8.1 Capacité de base

| Date               | Sens           | Heure | Capacité |
| ------------------ | -------------- | ----: | -------: |
| Chaque jour ouvert | Cotonou → Lomé | 07h00 |        3 |
| Chaque jour ouvert | Lomé → Cotonou | 16h00 |        3 |

---

## 8.2 Statuts d’un créneau

Un créneau peut être :

* ouvert ;
* presque complet ;
* complet ;
* fermé manuellement ;
* annulé ;
* reporté.

---

## 8.3 Règle de confirmation

Une place est déduite uniquement si :

* le paiement est confirmé automatiquement ; ou
* le paiement est validé manuellement par un administrateur autorisé.

Une réservation non payée reste en attente.

---

## 8.4 Réservation non payée

Statuts possibles :

* créée ;
* en attente de paiement ;
* paiement initié ;
* expirée ;
* annulée.

Règle recommandée :

* une réservation non payée expire après un délai défini ;
* recommandation : 30 minutes à 1 heure ;
* après expiration, la place redevient disponible.

---

## 8.5 Créneau complet

Quand les 3 places d’un créneau sont confirmées :

* le créneau devient complet ;
* il ne peut plus être sélectionné ;
* le système propose la prochaine date disponible ;
* l’administrateur peut ouvrir un véhicule supplémentaire si nécessaire.

[CONFIANCE : HAUTE]
Cette règle est critique pour éviter la survente.

---

# 9. Parcours de réservation client

## Étape 1 — Choix de la formule

Champ obligatoire :

* Covoiturage VIP — 10 000 FCFA / personne ;
* Privatisation VIP — à partir de 40 000 FCFA.

---

## Étape 2 — Informations client

Champs obligatoires :

* nom ;
* prénoms ;
* nationalité ;
* numéro WhatsApp ;
* pièce d’identité ;
* besoin de visa : oui / non ;
* carte jaune vaccin fièvre jaune : oui / non ;
* acceptation des conditions générales.

Champs recommandés :

* adresse e-mail ;
* personne à contacter en cas d’urgence ;
* remarque particulière.

---

## Étape 3 — Détails du trajet

Champs obligatoires :

* sens du trajet ;
* date du voyage ;
* heure de départ automatiquement liée au sens ;
* lieu d’embarquement ;
* nombre de passagers ;
* formule choisie.

Règles :

* Cotonou → Lomé correspond à 07h00 ;
* Lomé → Cotonou correspond à 16h00 ;
* les lieux affichés dépendent du sens du trajet ;
* les dates complètes ne sont plus sélectionnables.

---

## Étape 4 — Voyage urgent

Champ :

* voyage urgent moins de 24h : oui / non.

Règles :

* si oui, un supplément peut être appliqué ;
* l’administrateur peut exiger une validation manuelle ;
* le client doit voir le tarif final avant paiement.

[JUGEMENT] L’urgence est une opportunité de marge, mais elle doit être transparente pour éviter les litiges.

---

## Étape 5 — Bagages et colis

Champs :

* nombre de bagages ;
* type : valise, sac, colis, autre ;
* taille approximative ;
* poids approximatif ;
* colis seul : oui / non ;
* commentaire.

Règles :

* l’administrateur peut refuser un bagage incompatible ;
* les objets interdits doivent être mentionnés ;
* les colis doivent être rattachés à un expéditeur et un destinataire si l’activité colis est activée.

---

## Étape 6 — Collation à bord

### Pour le départ matin — 07h00

Choix crêpe :

* sucrée ;
* salée.

Choix boisson :

* café ;
* thé.

### Pour le retour — 16h00

Choix boisson uniquement :

* café ;
* thé.

Règles :

* les préférences doivent être visibles dans le back-office ;
* les préférences doivent être regroupées par voyage ;
* l’équipe doit pouvoir voir la quantité totale à préparer par jour.

[INFÉRENCE] La collation est un élément différenciant premium. Elle doit être suivie comme une donnée opérationnelle, pas seulement décorative.

---

## Étape 7 — Hébergement

Question :

* avez-vous besoin d’un logement ? oui / non.

Si oui :

* ville souhaitée : Lomé ou Cotonou ;
* zone souhaitée ;
* budget ;
* type :

  * chambre salon ;
  * appartement meublé ;
  * haut standing ;
* nombre de nuits ;
* nombre de personnes ;
* date d’arrivée ;
* date de départ.

Règles :

* la demande d’hébergement ne doit pas bloquer la réservation transport ;
* elle doit créer une opportunité commerciale séparée ;
* elle doit avoir son propre statut.

Statuts hébergement :

* reçu ;
* en traitement ;
* proposition envoyée ;
* confirmé ;
* annulé.

---

## Étape 8 — Choix du véhicule

Applicable uniquement à la privatisation.

Véhicules initiaux :

* Honda Civic 2013 ;
* Toyota Camry 2009.

Mention obligatoire :

> Selon disponibilité.

Règles :

* le client peut exprimer une préférence ;
* l’administrateur confirme le véhicule final ;
* le véhicule réellement utilisé doit être enregistré.

---

## Étape 9 — Paiement

Lien de paiement actuel :

`https://direct.kkiapay.me/42362/ticket-le-transporteur-vip-C4qrszIzt`

Modes de paiement à afficher :

* paiement via Kkiapay ;
* paiement par carte Visa ;
* preuve de paiement si nécessaire.

Texte obligatoire :

> Votre réservation est confirmée uniquement après validation du paiement.

Bouton recommandé :

> PAYER ET CONFIRMER MA PLACE VIP

---

## Étape 10 — Confirmation

Après paiement validé, le client reçoit :

* numéro de réservation ;
* nom complet ;
* formule ;
* date ;
* sens du trajet ;
* heure ;
* lieu d’embarquement ;
* lien Google Maps ;
* montant payé ;
* statut : confirmé ;
* rappel des documents ;
* rappel de ponctualité ;
* contact WhatsApp.

---

# 10. Paiement

## 10.1 Objectif

Le système doit permettre de recevoir les paiements de manière sécurisée, locale et internationale.

---

## 10.2 Lien de paiement

Lien officiel :

`https://direct.kkiapay.me/42362/ticket-le-transporteur-vip-C4qrszIzt`

Règles :

* le lien doit être affiché après création de réservation ;
* la réservation doit avoir un identifiant avant paiement ;
* le client doit pouvoir revenir au système après paiement ou déposer une preuve ;
* le statut paiement doit être suivi dans le back-office.

---

## 10.3 Paiement Visa

[FAIT] Le service doit être mis à jour pour permettre le paiement par carte Visa.

Règles strictes :

* ne jamais collecter directement les numéros de carte dans le formulaire ;
* ne jamais demander les informations de carte par WhatsApp ;
* ne jamais stocker les données complètes de carte bancaire ;
* rediriger vers un environnement sécurisé ;
* afficher clairement que Visa est accepté pour les clients internationaux.

---

## 10.4 Statuts paiement

Chaque paiement doit avoir un statut :

* non initié ;
* initié ;
* en attente ;
* confirmé ;
* échoué ;
* expiré ;
* preuve reçue ;
* preuve en vérification ;
* preuve validée ;
* preuve rejetée ;
* remboursé ;
* contesté ;
* validé manuellement.

---

## 10.5 Preuve de paiement

Le client peut téléverser une preuve.

Champs :

* fichier preuve ;
* montant payé ;
* date de paiement ;
* nom utilisé pour le paiement ;
* référence de transaction ;
* commentaire.

Règle stricte :

> Une preuve de paiement ne doit pas confirmer automatiquement une réservation. Elle doit être validée par confirmation fiable ou par administrateur autorisé.

---

## 10.6 Validation manuelle

Si un paiement est validé manuellement, le système doit enregistrer :

* administrateur ;
* date ;
* heure ;
* motif ;
* preuve consultée ;
* référence ;
* commentaire interne.

Règle :

> Une validation manuelle doit être historisée et non supprimable.

---

# 11. Conditions générales

Le client doit accepter les conditions avant paiement.

Conditions minimales :

1. La réservation est confirmée uniquement après paiement validé.
2. Le client doit être présent avant l’heure de départ.
3. Les pièces obligatoires doivent être disponibles.
4. Le client est responsable de la validité de ses documents.
5. En cas de retard du client, le véhicule peut partir sans remboursement.
6. Les bagages doivent être déclarés.
7. Certains objets peuvent être refusés.
8. Les remboursements ou reports sont soumis aux règles affichées.
9. LE TRANSPORTEUR VIP peut reporter ou annuler un trajet en cas de force majeure.
10. Les données client sont utilisées pour gérer la réservation, le voyage, la sécurité, la conformité et la relation commerciale.

---

# 12. Gestion des véhicules

## 12.1 Véhicules initiaux

### Honda Civic 2013

Informations :

* propriétaire : KOUASSI EZÉCHIEL GILDAS ;
* assurance : août 2026 ;
* visite technique : août 2026 ;
* TVM : avril 2027.

### Toyota Camry 2009

Informations :

* propriétaire : KOUASSI EZÉCHIEL GILDAS ;
* assurance : 27 mars 2027 ;
* visite technique : 08 août 2026 ;
* TVM : avril 2027.

---

## 12.2 Affichage client

Texte recommandé :

> Véhicules assurés, suivis et contrôlés régulièrement.

[JUGEMENT] Les détails administratifs complets doivent rester dans le back-office. Côté client, il vaut mieux afficher un message rassurant et premium.

---

## 12.3 Suivi véhicule

Chaque véhicule doit avoir :

* marque ;
* modèle ;
* année ;
* immatriculation ;
* propriétaire ;
* assurance ;
* visite technique ;
* TVM ;
* statut : actif, indisponible, en maintenance, expiré ;
* nombre de voyages ;
* revenus générés ;
* incidents ;
* note moyenne associée.

---

## 12.4 Véhicule réellement utilisé

Règle critique :

> Les statistiques doivent être basées sur le véhicule réellement utilisé, pas seulement sur le véhicule prévu.

Le chauffeur ou l’administrateur doit confirmer le véhicule du voyage du jour.

---

# 13. Gestion des chauffeurs

Chaque chauffeur doit avoir une fiche :

* nom ;
* prénoms ;
* numéro WhatsApp ;
* pièce d’identité ;
* permis de conduire ;
* statut : actif, suspendu, inactif ;
* véhicules autorisés ;
* voyages réalisés ;
* note moyenne ;
* incidents ;
* commentaires clients ;
* taux de ponctualité ;
* taux d’annulation ;
* date d’ajout.

---

## 13.1 Affectation chauffeur

L’administrateur doit pouvoir :

* affecter un chauffeur à un voyage ;
* modifier l’affectation ;
* voir l’historique des changements ;
* empêcher l’affectation d’un chauffeur suspendu ;
* consulter la note du chauffeur avant affectation.

---

## 13.2 Notation chauffeur

Après le voyage, le client doit pouvoir noter :

* ponctualité ;
* conduite ;
* courtoisie ;
* sécurité perçue ;
* communication ;
* propreté du véhicule ;
* note globale chauffeur.

Échelle recommandée :

* 1 à 5 étoiles ;
* commentaire facultatif ;
* signalement incident possible.

---

## 13.3 Notation du service général

Le client doit aussi noter :

* facilité de réservation ;
* paiement ;
* communication avec l’équipe ;
* confort ;
* collation ;
* expérience globale.

[INFÉRENCE] La note chauffeur doit être séparée de la note service pour ne pas pénaliser un chauffeur à cause d’un problème de paiement, de formulaire ou de communication administrative.

[CONFIANCE : HAUTE]
Cette séparation est indispensable pour décider quels chauffeurs garder sur la durée.

---

# 14. Gestion des voyages

Chaque voyage doit contenir :

* identifiant voyage ;
* date ;
* sens ;
* heure ;
* capacité ;
* statut ;
* chauffeur affecté ;
* véhicule prévu ;
* véhicule réellement utilisé ;
* passagers confirmés ;
* bagages ;
* collations ;
* revenus ;
* incidents ;
* heure réelle de départ ;
* heure réelle d’arrivée.

---

## 14.1 Statuts voyage

* planifié ;
* ouvert à la réservation ;
* presque complet ;
* complet ;
* fermé ;
* chauffeur affecté ;
* véhicule affecté ;
* en cours ;
* terminé ;
* annulé ;
* reporté.

---

## 14.2 Liste passagers du jour

Le back-office doit permettre de voir par voyage :

* nom du passager ;
* WhatsApp ;
* nationalité ;
* lieu d’embarquement ;
* paiement ;
* documents ;
* bagages ;
* collation ;
* remarques ;
* statut présence : présent, absent, en retard, no-show.

---

# 15. Programme de fidélité

## 15.1 Objectif

Encourager les clients réguliers et augmenter le taux de réachat.

---

## 15.2 Règle de comptabilisation

Seuls comptent dans la fidélité :

* les voyages payés ;
* les voyages confirmés ;
* les voyages réellement effectués.

Ne comptent pas :

* réservation non payée ;
* réservation annulée ;
* no-show ;
* paiement remboursé ;
* voyage frauduleux ou contesté.

---

## 15.3 Identification du client

Le client doit être reconnu par :

* numéro WhatsApp ;
* nom et prénoms ;
* historique de réservation ;
* éventuellement pièce d’identité.

[INFÉRENCE] Le numéro WhatsApp doit être l’identifiant principal au début, car il correspond au canal commercial réel.

---

## 15.4 Paliers recommandés

### Palier 1 — Nouveau client

* 1 à 4 voyages effectués.

### Palier 2 — Client fidèle

* 5 voyages effectués ;
* avantage léger possible.

### Palier 3 — Client Privilège

* 10 voyages effectués ;
* coupon de réduction ou avantage.

### Palier 4 — Client VIP

* 25 voyages effectués ;
* réduction supérieure ou priorité de réservation.

### Palier 5 — Ambassadeur

* 50 voyages effectués ;
* avantage fort ou voyage offert sous conditions.

### Palier 6 — Elite

* 100 voyages effectués ;
* statut honorifique ou carte fidélité spéciale.

[JUGEMENT] Le seuil de **10 voyages** est le bon déclencheur initial. Le seuil de 100 voyages doit rester un objectif symbolique long terme.

---

## 15.5 Coupons

Chaque coupon doit avoir :

* code unique ;
* client associé ou non ;
* type : réduction fixe, pourcentage, voyage offert, avantage ;
* valeur ;
* date de création ;
* date d’expiration ;
* nombre d’utilisations ;
* statut : actif, utilisé, expiré, annulé ;
* conditions d’utilisation.

Règles :

* un coupon usage unique ne peut pas être réutilisé ;
* un coupon client ne peut pas être transféré sauf autorisation ;
* toute utilisation doit être historisée ;
* l’administrateur peut annuler un coupon.

---

# 16. Acquisition marketing

Le formulaire doit demander :

> Comment avez-vous connu LE TRANSPORTEUR VIP ?

Options :

* WhatsApp ;
* TikTok ;
* recommandation ;
* Facebook ;
* Instagram ;
* Google ;
* ancien client ;
* autre.

[INFÉRENCE] Le système doit suivre non seulement les demandes par canal, mais surtout les **réservations payées par canal**.

---

# 17. Notifications

## 17.1 Notifications client

Le client doit recevoir :

* réservation créée ;
* lien de paiement ;
* rappel de paiement ;
* paiement confirmé ;
* réservation confirmée ;
* lieu d’embarquement avec lien Maps ;
* rappel avant départ ;
* changement éventuel ;
* demande de notation après voyage ;
* coupon gagné.

---

## 17.2 Notifications administrateur

L’administrateur doit recevoir :

* nouvelle réservation ;
* réservation urgente ;
* paiement reçu ;
* preuve de paiement déposée ;
* document manquant ;
* créneau presque complet ;
* créneau complet ;
* demande d’hébergement ;
* mauvaise note client ;
* incident chauffeur.

---

## 17.3 Notifications chauffeur

Le chauffeur doit recevoir :

* voyage assigné ;
* liste des passagers ;
* lieux d’embarquement ;
* changement éventuel ;
* rappel de départ ;
* demande de confirmation du véhicule utilisé.

---

# 18. Tableaux de bord et statistiques

## 18.1 Statistiques commerciales

À afficher :

* chiffre d’affaires par jour ;
* chiffre d’affaires par semaine ;
* chiffre d’affaires par mois ;
* nombre de réservations ;
* nombre de réservations payées ;
* taux de conversion demande → paiement ;
* taux de no-show ;
* canal d’acquisition ;
* clients récurrents ;
* coupons utilisés ;
* demandes d’hébergement.

---

## 18.2 Statistiques opérationnelles

À afficher :

* voyages réalisés ;
* trajets Cotonou → Lomé ;
* trajets Lomé → Cotonou ;
* taux de remplissage ;
* places disponibles ;
* places perdues ;
* retards ;
* annulations ;
* bagages transportés ;
* demandes urgentes ;
* incidents.

---

## 18.3 Statistiques par véhicule

À afficher :

* nombre de voyages par véhicule ;
* revenus générés ;
* nombre de passagers transportés ;
* incidents ;
* note moyenne associée ;
* jours d’utilisation ;
* périodes d’indisponibilité ;
* documents bientôt expirés.

---

## 18.4 Statistiques par chauffeur

À afficher :

* voyages effectués ;
* note moyenne ;
* nombre d’avis ;
* incidents ;
* retards ;
* plaintes ;
* revenus générés ;
* taux de satisfaction ;
* taux de ponctualité.

---

# 19. Sécurité globale

## 19.1 Données sensibles

Données sensibles :

* pièces d’identité ;
* documents de voyage ;
* nationalité ;
* numéros WhatsApp ;
* preuves de paiement ;
* historique de voyages ;
* notes et incidents.

Règles :

* accès limité par rôle ;
* fichiers protégés ;
* liens non publics ;
* journalisation des accès ;
* suppression ou archivage selon règle interne ;
* impossibilité d’indexer les documents client publiquement.

---

## 19.2 Paiement

Règles strictes :

* ne jamais stocker les données complètes de carte bancaire ;
* chaque paiement doit être lié à une réservation ;
* chaque paiement doit avoir une référence ;
* toute validation manuelle doit être historisée ;
* une preuve ne confirme pas automatiquement une réservation ;
* aucune confirmation sans paiement validé ou décision admin tracée.

---

## 19.3 Contrôle des accès

Rôles à prévoir :

* client ;
* chauffeur ;
* agent opérationnel ;
* administrateur ;
* super administrateur.

Règle :

> Chaque rôle ne doit voir que les informations nécessaires à son action.

---

## 19.4 Journalisation obligatoire

Le système doit journaliser :

* création réservation ;
* modification réservation ;
* paiement initié ;
* paiement confirmé ;
* paiement échoué ;
* preuve téléversée ;
* validation manuelle ;
* annulation ;
* changement chauffeur ;
* changement véhicule ;
* confirmation véhicule réel ;
* création coupon ;
* utilisation coupon ;
* accès aux documents sensibles.

---

## 19.5 Anti-fraude et anti-doublon

Le système doit détecter :

* même client ;
* même numéro WhatsApp ;
* même date ;
* même trajet ;
* double réservation ;
* double paiement ;
* preuve déjà utilisée ;
* coupon déjà utilisé.

---

# 20. Données principales à prévoir

## 20.1 Client

* identifiant client ;
* nom ;
* prénoms ;
* nationalité ;
* WhatsApp ;
* e-mail ;
* pièce d’identité ;
* besoin visa ;
* carte jaune ;
* historique voyages ;
* fidélité ;
* coupons ;
* notes données.

---

## 20.2 Réservation

* identifiant réservation ;
* client ;
* formule ;
* trajet ;
* date ;
* heure ;
* lieu d’embarquement ;
* lien Maps ;
* statut réservation ;
* montant ;
* paiement ;
* bagages ;
* collation ;
* hébergement ;
* urgence ;
* canal d’acquisition ;
* conditions acceptées.

---

## 20.3 Paiement

* identifiant paiement ;
* réservation associée ;
* montant ;
* devise ;
* mode : Kkiapay, Visa, autre ;
* lien utilisé ;
* référence ;
* preuve ;
* statut ;
* validation automatique ou manuelle ;
* validé par ;
* date de validation ;
* commentaire interne.

---

## 20.4 Lieu d’embarquement

* identifiant lieu ;
* nom ;
* ville ;
* pays ;
* sens du trajet ;
* lien Google Maps ;
* instructions ;
* statut ;
* ordre d’affichage.

Lieux initiaux :

| Sens           | Lieu                           | Lien                                        |
| -------------- | ------------------------------ | ------------------------------------------- |
| Cotonou → Lomé | Gbedjrominde                   | `https://maps.app.goo.gl/XdytipQkjoZwaUNYA` |
| Cotonou → Lomé | Pharmacie St Paul, CEG Godomey | `https://maps.app.goo.gl/hHcu17cDXrR7Ae7r7` |
| Lomé → Cotonou | CIM Togo                       | `https://maps.app.goo.gl/8vuLWYC8evJ7sfqw9` |
| Lomé → Cotonou | Dekon — Festival des Glaces    | `https://maps.app.goo.gl/ZRWZ941TkT6zTEty9` |

---

## 20.5 Voyage

* identifiant voyage ;
* date ;
* sens ;
* heure ;
* capacité ;
* chauffeur ;
* véhicule prévu ;
* véhicule réel ;
* passagers ;
* statut ;
* départ réel ;
* arrivée réelle ;
* incidents.

---

## 20.6 Chauffeur

* identité ;
* contact ;
* permis ;
* statut ;
* véhicules autorisés ;
* voyages ;
* notes ;
* incidents ;
* ponctualité.

---

## 20.7 Véhicule

* marque ;
* modèle ;
* année ;
* propriétaire ;
* immatriculation ;
* assurance ;
* visite technique ;
* TVM ;
* statut ;
* voyages associés ;
* revenus ;
* incidents ;
* note moyenne.

---

## 20.8 Coupon

* code ;
* client ;
* type ;
* valeur ;
* conditions ;
* statut ;
* expiration ;
* utilisation.

---

# 21. Critères d’acceptation

## 21.1 Réservation

Le système est accepté si :

* un client ne peut pas réserver sans informations obligatoires ;
* un client ne peut pas réserver sans choisir une formule ;
* un client ne peut pas réserver sans choisir un trajet ;
* un client ne peut pas réserver une date complète ;
* une réservation non payée n’est pas confirmée ;
* une réservation payée déduit une place ;
* le système propose la prochaine disponibilité quand un créneau est complet.

---

## 21.2 Paiement

Le système est accepté si :

* le lien Kkiapay est affiché ou déclenché après réservation ;
* le paiement Visa est prévu dans le parcours ;
* le client voit clairement que la réservation dépend du paiement ;
* une preuve de paiement ne confirme pas automatiquement ;
* une validation manuelle est historisée ;
* un paiement échoué ne confirme pas la réservation ;
* un paiement validé confirme la réservation.

---

## 21.3 Lieux d’embarquement

Le système est accepté si :

* les quatre lieux sont disponibles ;
* chaque lieu est lié au bon trajet ;
* chaque lieu contient son lien Google Maps ;
* le client reçoit le lien Maps après confirmation ;
* l’administrateur peut activer ou désactiver un lieu ;
* l’administrateur peut modifier un lien Maps.

---

## 21.4 Chauffeurs

Le système est accepté si :

* l’administrateur peut créer un chauffeur ;
* l’administrateur peut affecter un chauffeur à un voyage ;
* un chauffeur suspendu ne peut pas être affecté ;
* le client peut noter le chauffeur après voyage ;
* les notes chauffeur sont consultables.

---

## 21.5 Véhicules

Le système est accepté si :

* l’administrateur peut créer un véhicule ;
* l’administrateur peut affecter un véhicule à un voyage ;
* le véhicule réellement utilisé peut être confirmé ;
* les statistiques par véhicule sont disponibles ;
* les documents véhicule ont des dates d’expiration.

---

## 21.6 Fidélité

Le système est accepté si :

* seuls les voyages payés et effectués comptent ;
* un voyage annulé ne compte pas ;
* un no-show ne compte pas ;
* après 10 voyages, un coupon peut être généré ;
* un coupon utilisé ne peut pas être réutilisé s’il est usage unique.

---

# 22. Priorisation recommandée

## Version 1 — Lancement indispensable

À développer en priorité :

1. formulaire de réservation ;
2. choix formule ;
3. choix trajet ;
4. lieux d’embarquement avec liens Maps ;
5. disponibilité 3 places matin / 3 places soir ;
6. lien Kkiapay ;
7. paiement Visa prévu ;
8. preuve de paiement ;
9. confirmation après paiement ;
10. back-office réservations ;
11. documents client ;
12. bagages ;
13. collation ;
14. gestion chauffeurs ;
15. gestion véhicules ;
16. véhicule réel utilisé ;
17. notifications client/admin ;
18. conditions générales.

---

## Version 2 — Optimisation

À ajouter ensuite :

1. notation chauffeur ;
2. notation service général ;
3. fidélité après 10 voyages ;
4. coupons ;
5. alertes documents véhicules ;
6. demandes d’hébergement structurées ;
7. statistiques par canal marketing ;
8. suivi des incidents ;
9. exports administratifs.

---

## Version 3 — Croissance

À ajouter plus tard :

1. liste d’attente ;
2. plusieurs véhicules par créneau ;
3. aller-retour dans une seule réservation ;
4. gestion colis indépendante ;
5. compte client complet ;
6. carte fidélité digitale ;
7. scoring chauffeur ;
8. prévision de demande ;
9. ouverture à d’autres trajets.

---

# 23. Risques majeurs et parades

## Risque 1 — Survente

Cause :

* plusieurs clients paient presque en même temps.

Parade :

* confirmation de place uniquement après paiement ;
* verrouillage de capacité ;
* contrôle final avant confirmation ;
* expiration des réservations non payées.

[CONFIANCE : HAUTE]
C’est le risque opérationnel prioritaire.

---

## Risque 2 — Faux paiement

Cause :

* preuve falsifiée ou paiement non retrouvé.

Parade :

* preuve en statut “à vérifier” ;
* validation par référence ;
* validation manuelle historisée ;
* aucun statut confirmé sur simple image.

---

## Risque 3 — Mauvaise donnée véhicule

Cause :

* véhicule prévu différent du véhicule réellement utilisé.

Parade :

* champ “véhicule réel utilisé” obligatoire ;
* confirmation chauffeur ou admin ;
* historique des modifications.

---

## Risque 4 — Mauvaise évaluation chauffeur

Cause :

* mélange entre problème chauffeur et problème service.

Parade :

* note chauffeur séparée ;
* note service général séparée ;
* commentaires catégorisés.

---

## Risque 5 — Données sensibles exposées

Cause :

* pièces d’identité ou preuves de paiement mal sécurisées.

Parade :

* accès limité par rôle ;
* liens privés ;
* journalisation ;
* archivage contrôlé.

---

# 24. Textes recommandés côté client

## 24.1 Titre

**FORMULAIRE DE RÉSERVATION — LE TRANSPORTEUR VIP**
Voyagez entre Cotonou 🇧🇯 et Lomé 🇹🇬 avec confort, sécurité et classe.

---

## 24.2 Bloc formule

**Choisissez votre formule de voyage :**

* 🚗 Covoiturage VIP — 10 000 FCFA / personne
* 👑 Privatisation VIP — à partir de 40 000 FCFA

---

## 24.3 Bloc paiement

**Paiement sécurisé**

Payez votre réservation via Kkiapay.
Le paiement par carte Visa est disponible pour les clients locaux et internationaux.

**Lien de paiement :**
`https://direct.kkiapay.me/42362/ticket-le-transporteur-vip-C4qrszIzt`

Message obligatoire :

> Votre réservation est confirmée uniquement après validation du paiement.

Bouton :

**PAYER ET CONFIRMER MA PLACE VIP**

---

## 24.4 Bloc lieux Cotonou

**Départ Cotonou → Lomé — 07h00**

Choisissez votre lieu d’embarquement :

* Gbedjrominde
  `https://maps.app.goo.gl/XdytipQkjoZwaUNYA`

* Pharmacie St Paul, CEG Godomey
  `https://maps.app.goo.gl/hHcu17cDXrR7Ae7r7`

---

## 24.5 Bloc lieux Lomé

**Départ Lomé → Cotonou — 16h00**

Choisissez votre lieu d’embarquement :

* CIM Togo
  `https://maps.app.goo.gl/8vuLWYC8evJ7sfqw9`

* Dekon — Festival des Glaces
  `https://maps.app.goo.gl/ZRWZ941TkT6zTEty9`

---

## 24.6 Bouton final

**RÉSERVER MA PLACE VIP MAINTENANT**

Sous-texte :

> Places limitées. La réservation est confirmée uniquement après paiement validé.

---

# 25. Synthèse finale pour l’équipe de développement

## À implémenter impérativement

1. Réservation Cotonou ↔ Lomé.
2. Capacité limitée à 3 voyageurs par créneau.
3. Deux créneaux fixes :

   * Cotonou → Lomé : 07h00 ;
   * Lomé → Cotonou : 16h00.
4. Lieux d’embarquement avec Google Maps :

   * Gbedjrominde ;
   * Pharmacie St Paul, CEG Godomey ;
   * CIM Togo ;
   * Dekon — Festival des Glaces.
5. Paiement via lien Kkiapay :

   * `https://direct.kkiapay.me/42362/ticket-le-transporteur-vip-C4qrszIzt`
6. Support du paiement par carte Visa.
7. Confirmation uniquement après paiement validé.
8. Preuve de paiement avec validation.
9. Back-office de gestion des réservations.
10. Gestion chauffeurs.
11. Gestion véhicules.
12. Véhicule réel utilisé par voyage.
13. Notation chauffeur.
14. Notation service général.
15. Fidélité après voyages effectués.
16. Coupon après 10 voyages.
17. Gestion documents client.
18. Gestion bagages.
19. Gestion collation.
20. Gestion hébergement comme upsell.
21. Statistiques commerciales, véhicules, chauffeurs et trajets.
22. Sécurité stricte sur documents, paiements et accès.

---

# 26. Conclusion opérationnelle

[INFÉRENCE] Le cœur du système repose sur quatre verrous :

1. **Disponibilité contrôlée** : pas plus de 3 voyageurs confirmés par créneau.
2. **Paiement validé** : aucune réservation confirmée sans paiement.
3. **Exploitation tracée** : chauffeur et véhicule réel enregistrés pour chaque voyage.
4. **Fidélisation mesurable** : seuls les voyages payés et effectués comptent.

[JUGEMENT] Pour le lancement, il faut privilégier la robustesse opérationnelle plutôt que trop de fonctionnalités secondaires. Le vrai risque n’est pas de manquer une option ; le vrai risque est de mal gérer les places, les paiements, les chauffeurs et les véhicules.

[CONFIANCE : HAUTE]
Ce qui ferait changer la recommandation : si LE TRANSPORTEUR VIP décide dès le départ d’exploiter plusieurs véhicules par créneau, plusieurs villes ou plusieurs catégories tarifaires complexes.
