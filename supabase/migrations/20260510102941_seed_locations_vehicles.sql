/*
  # Seed initial data

  Inserts the four boarding points and two initial vehicles.
*/

INSERT INTO embarkation_locations (name, city, country, direction, maps_url, display_order) VALUES
  ('Gbedjrominde', 'Cotonou', 'Benin', 'cotonou_to_lome', 'https://maps.app.goo.gl/XdytipQkjoZwaUNYA', 1),
  ('Pharmacie St Paul, CEG Godomey', 'Cotonou', 'Benin', 'cotonou_to_lome', 'https://maps.app.goo.gl/hHcu17cDXrR7Ae7r7', 2),
  ('CIM Togo', 'Lome', 'Togo', 'lome_to_cotonou', 'https://maps.app.goo.gl/8vuLWYC8evJ7sfqw9', 1),
  ('Dekon - Festival des Glaces', 'Lome', 'Togo', 'lome_to_cotonou', 'https://maps.app.goo.gl/ZRWZ941TkT6zTEty9', 2)
ON CONFLICT DO NOTHING;

INSERT INTO vehicles (make, model, year, owner, insurance_expiry, inspection_expiry, tvm_expiry, status) VALUES
  ('Honda', 'Civic', 2013, 'KOUASSI EZECHIEL GILDAS', '2026-08-31', '2026-08-31', '2027-04-30', 'active'),
  ('Toyota', 'Camry', 2009, 'KOUASSI EZECHIEL GILDAS', '2027-03-27', '2026-08-08', '2027-04-30', 'active')
ON CONFLICT DO NOTHING;
