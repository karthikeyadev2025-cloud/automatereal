-- Starter catalogue, rewards and EMI slabs.
-- Product prices, BV and reward values are starting figures: set your real numbers in the admin panel.

insert into product_categories (name, sort) values
  ('Touch Switch Boards', 1), ('Smart Modules', 2), ('Touch Screen Panels', 3),
  ('Lighting & Curtains', 4), ('Gate & Security', 5), ('Home Packages', 6)
on conflict do nothing;

insert into products (category_id, sku, name, description, image_url, mrp, price, gst_rate, bv, b2b_eligible, b2c_eligible, sort) values
  (1, 'RA-TSB-02', 'Smart Touch Switch Board 2 Module', 'Glass touch switch board with 2 smart switches, app, voice and offline control.', '/img/products/touch-switch.jpg', 6999, 5499, 18, 2500, true, true, 1),
  (1, 'RA-TSB-04', 'Smart Touch Switch Board 4 Module', 'Glass touch board, 4 switches, works on Wi-Fi and without internet.', '/img/products/touch-switch.jpg', 9999, 7999, 18, 3600, true, true, 2),
  (1, 'RA-TSB-08', 'Smart Touch Switch Board 8 Module', '8 switch + fan regulator glass board with scheduling and scenes.', '/img/products/touch-switch.jpg', 15999, 12999, 18, 6000, true, true, 3),
  (2, 'RA-RTM-04', 'Retrofit Smart Module 4 Channel', 'Fits behind your existing switches. Automate your home with no rewiring.', '/img/products/retrofit.jpg', 5499, 4299, 18, 2000, true, true, 4),
  (2, 'RA-DTS-01', 'Digital Touch Sensor', 'Motion and touch sensor for automatic lighting and energy saving.', '/img/products/sensor.jpg', 2999, 2299, 18, 1000, true, true, 5),
  (3, 'RA-TSP-07', 'Smart Touch Screen Panel 7"', 'Wall mounted control panel for lights, fans, curtains, AC and scenes.', '/img/products/panel.jpg', 34999, 28999, 18, 13500, true, true, 6),
  (2, 'RA-IRR-01', 'Smart IR Remote', 'Control AC, TV and set-top box from your phone or by voice.', '/img/products/ir-remote.jpg', 3499, 2699, 18, 1200, true, true, 7),
  (4, 'RA-RGB-01', 'RGB Lighting Controller', 'Millions of colours, scenes and music sync for LED strips.', '/img/products/rgb.jpg', 3999, 3199, 18, 1400, true, true, 8),
  (4, 'RA-CUR-01', 'Smart Curtain Motor with Track', 'Silent curtain motor with app, remote, voice and timer control.', '/img/products/curtain.jpg', 24999, 19999, 18, 9000, true, true, 9),
  (5, 'RA-GTC-01', 'Smart Gate Controller', 'Open and close sliding or swing gates from anywhere.', '/img/products/gate.jpg', 18999, 15499, 18, 7000, true, true, 10),
  (6, 'RA-PKG-2BHK', 'Smart Home Package 2BHK', 'Complete 2BHK automation: boards, IR remote, sensor and installation.', '/img/products/package.jpg', 89999, 74999, 18, 35000, true, true, 11),
  (6, 'RA-PKG-3BHK', 'Smart Home Package 3BHK', 'Complete 3BHK automation with touch screen panel and curtain motor.', '/img/products/package.jpg', 159999, 134999, 18, 62000, true, true, 12)
on conflict (sku) do nothing;

insert into achievements (title, description, required_bv, reward_amount, reward_item, is_car_down_payment, sort) values
  ('Silver Achiever',     'Smart watch reward',                    100000,   3000,  'Smart watch',          false, 1),
  ('Gold Achiever',       'Smartphone reward',                     300000,   10000, 'Smartphone',           false, 2),
  ('Platinum Achiever',   'Laptop reward',                         750000,   35000, 'Laptop',               false, 3),
  ('Diamond Achiever',    'Bike down payment',                     1500000,  50000, 'Bike',                 false, 4),
  ('Car Down Payment',    'Car down payment. Unlocks monthly EMI support.', 3000000, 150000, 'Car down payment', true, 5),
  ('Crown Ambassador',    'International trip for two',            10000000, 300000, 'International trip',  false, 6)
on conflict do nothing;

insert into emi_slabs (title, required_bv, amount) values
  ('EMI Support Rs 15,000', 225000, 15000),
  ('EMI Support Rs 30,000', 450000, 30000),
  ('EMI Support Rs 45,000', 650000, 45000)
on conflict do nothing;
