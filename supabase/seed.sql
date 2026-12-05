-- Starter catalogue, ranks, fixed incentives and EMI slabs.
-- MRP and GST are starting figures: set your real prices in Admin > Products.
-- DP and BV are left empty so they follow the plan settings (DP = MRP - 15%, BV = % of price after GST);
-- type a value on a product to fix it for that product only.

insert into product_categories (name, sort) values
  ('Touch Switch Boards', 1), ('Smart Modules', 2), ('Touch Screen Panels', 3),
  ('Lighting & Curtains', 4), ('Gate & Security', 5), ('Home Packages', 6)
on conflict do nothing;

insert into products (category_id, sku, name, description, image_url, mrp, gst_rate, b2b_eligible, b2c_eligible, sort) values
  (1, 'RA-TSB-02', 'Smart Touch Switch Board 2 Module', 'Glass touch switch board with 2 smart switches, app, voice and offline control.', '/img/products/touch-switch.jpg', 6999, 18, true, true, 1),
  (1, 'RA-TSB-04', 'Smart Touch Switch Board 4 Module', 'Glass touch board, 4 switches, works on Wi-Fi and without internet.', '/img/products/touch-switch.jpg', 9999, 18, true, true, 2),
  (1, 'RA-TSB-08', 'Smart Touch Switch Board 8 Module', '8 switch + fan regulator glass board with scheduling and scenes.', '/img/products/touch-switch.jpg', 15999, 18, true, true, 3),
  (2, 'RA-RTM-04', 'Retrofit Smart Module 4 Channel', 'Fits behind your existing switches. Automate your home with no rewiring.', '/img/products/retrofit.jpg', 5499, 18, true, true, 4),
  (2, 'RA-DTS-01', 'Digital Touch Sensor', 'Motion and touch sensor for automatic lighting and energy saving.', '/img/products/sensor.jpg', 2999, 18, true, true, 5),
  (3, 'RA-TSP-07', 'Smart Touch Screen Panel 7"', 'Wall mounted control panel for lights, fans, curtains, AC and scenes.', '/img/products/panel.jpg', 34999, 18, true, true, 6),
  (2, 'RA-IRR-01', 'Smart IR Remote', 'Control AC, TV and set-top box from your phone or by voice.', '/img/products/ir-remote.jpg', 3499, 18, true, true, 7),
  (4, 'RA-RGB-01', 'RGB Lighting Controller', 'Millions of colours, scenes and music sync for LED strips.', '/img/products/rgb.jpg', 3999, 18, true, true, 8),
  (4, 'RA-CUR-01', 'Smart Curtain Motor with Track', 'Silent curtain motor with app, remote, voice and timer control.', '/img/products/curtain.jpg', 24999, 18, true, true, 9),
  (5, 'RA-GTC-01', 'Smart Gate Controller', 'Open and close sliding or swing gates from anywhere.', '/img/products/gate.jpg', 18999, 18, true, true, 10),
  (6, 'RA-KIT-STARTER', 'Smart Home Starter Kit', 'Business kit: touch boards, retrofit modules, IR remote and sensor.', '/img/products/package.jpg', 60000, 18, true, true, 11),
  (6, 'RA-PKG-3BHK', 'Smart Home Package 3BHK', 'Complete 3BHK automation with touch screen panel and curtain motor.', '/img/products/package.jpg', 159999, 18, true, true, 12)
on conflict (sku) do nothing;

-- Ranks for team difference income. TM rule is from the plan; the BV for higher ranks are starting
-- values: set the real targets in Admin > Ranks.
insert into ranks (code, name, percent, required_bv, window_months, sort) values
  ('TM',    'Team Manager',            3,   125000, 3, 1),
  ('STM',   'Senior Team Manager',     6,   250000, 3, 2),
  ('DM',    'Division Manager',        9,   500000, 3, 3),
  ('SDM',   'Senior Division Manager', 12, 1000000, 3, 4),
  ('AM',    'Area Manager',            15, 2000000, 3, 5),
  ('RM',    'Regional Manager',        18, 4000000, 3, 6),
  ('DIR',   'Director',                21, 7500000, 3, 7),
  ('ADIR',  'Area Director',           24, 15000000, 3, 8)
on conflict (code) do nothing;

-- Fixed incentives on lifetime matched BV
insert into achievements (title, description, required_bv, reward_amount, reward_item, is_car_down_payment, sort, is_active) values
  ('Business Kit Reward', '3 lakh matched BV: Rs 40,000 worth kit', 300000, 0, 'Rs 40,000 worth kit', false, 1, true),
  ('Car Down Payment', '30 lakh matched BV: Rs 2 lakh car down payment, then monthly EMI support for 60 months', 3000000, 0, 'Rs 2,00,000 car down payment', true, 2, true),
  ('House Fund', 'Details to be announced', 10000000, 0, 'House fund', false, 3, false)
on conflict do nothing;

-- Monthly EMI support after the car down payment (matched BV in the month)
insert into emi_slabs (title, required_bv, amount) values
  ('EMI Support Rs 15,000', 225000, 15000),
  ('EMI Support Rs 30,000', 450000, 30000),
  ('EMI Support Rs 45,000', 650000, 45000)
on conflict do nothing;
