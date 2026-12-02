-- Replace simple per-kg parcel pricing with category-based pricing
UPDATE app_settings
SET value = '{
  "enabled": true,
  "categories": [
    {"key": "petit", "label_fr": "Petit colis", "label_en": "Small parcel", "price": 2000, "description_fr": "Enveloppes, petits paquets", "description_en": "Envelopes, small packages"},
    {"key": "moyen", "label_fr": "Colis moyen", "label_en": "Medium parcel", "price": 5000, "description_fr": "Chaussures, sacs, petits appareils", "description_en": "Shoes, bags, small appliances"},
    {"key": "gros", "label_fr": "Gros colis", "label_en": "Large parcel", "price": 10000, "description_fr": "Valises, cartons volumineux", "description_en": "Suitcases, bulky boxes"},
    {"key": "portable", "label_fr": "Téléphone / Tablette", "label_en": "Phone / Tablet", "price": 5000, "description_fr": "Téléphones, tablettes, appareils électroniques", "description_en": "Phones, tablets, electronics"}
  ],
  "fragile_surcharge": 3000,
  "restricted_items_fr": "Nous ne transportons pas les poudres, le lait ou la farine.",
  "restricted_items_en": "We do not transport powders, milk, or flour.",
  "note_fr": "Les prix peuvent varier selon le volume et le poids. Colis moyens : 3 000 à 7 000 FCFA. Gros colis : 7 000 à 15 000 FCFA.",
  "note_en": "Prices may vary based on volume and weight. Medium parcels: 3,000 to 7,000 FCFA. Large parcels: 7,000 to 15,000 FCFA."
}'::jsonb,
    updated_at = now()
WHERE key = 'parcel_pricing';
