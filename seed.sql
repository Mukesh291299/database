-- Demo data: a placeholder employee + two trips with perdiem, matching the
-- reference "Search Perdiem" screen (T102868/PD2454, T102870/PD2453).
INSERT INTO employees (employee_id, full_name, email, designation, department)
VALUES ('demo.user', 'Demo User', 'demo.user@kgisl.com', 'Associate', 'General')
ON CONFLICT (employee_id) DO NOTHING;

INSERT INTO trips (trip_number, trip_name, employee_id, traveller_name, arrival_city, departure_date, request_date, status, region)
VALUES
    ('T102868', 'Mumbai Client Visit', 'demo.user', 'Demo User', 'Mumbai', '2026-07-28', '2026-07-21', 'ONGOING', 'South'),
    ('T102870', 'Mumbai Client Visit', 'demo.user', 'Demo User', 'Mumbai', '2026-07-28', '2026-07-21', 'ONGOING', 'South')
ON CONFLICT (trip_number) DO NOTHING;

INSERT INTO perdiem (trip_id, perdiem_number, city, travel_from, travel_to, amount, currency, approved_date)
SELECT id, 'PD2454', 'Mumbai', '2026-07-28', '2026-07-30', 3600.00, 'INR', '2026-07-21' FROM trips WHERE trip_number = 'T102868'
ON CONFLICT (perdiem_number) DO NOTHING;

INSERT INTO perdiem (trip_id, perdiem_number, city, travel_from, travel_to, amount, currency, approved_date)
SELECT id, 'PD2453', 'Mumbai', '2026-07-28', '2026-07-30', 3600.00, 'INR', '2026-07-21' FROM trips WHERE trip_number = 'T102870'
ON CONFLICT (perdiem_number) DO NOTHING;

INSERT INTO programs (code, name) VALUES
    ('60625', 'IAG COMMON INDIA'),
    ('99901', 'PSG'),
    ('99915', 'PCS')
ON CONFLICT (code) DO NOTHING;

-- Dummy Projects + Sub Projects per Program (only inserted the first time —
-- ON CONFLICT has nothing to key on here since names aren't unique, so this
-- block is written to be safe to re-run via a NOT EXISTS guard instead).
INSERT INTO projects (program_code, name)
SELECT v.program_code, v.name FROM (VALUES
    ('60625', 'IAG Core Platform'),
    ('60625', 'IAG Client Rollout'),
    ('99901', 'PSG Internal Tools'),
    ('99901', 'PSG Client Delivery'),
    ('99915', 'PCS Support Desk'),
    ('99915', 'PCS Migration Project')
) AS v(program_code, name)
WHERE NOT EXISTS (SELECT 1 FROM projects p WHERE p.program_code = v.program_code AND p.name = v.name);

INSERT INTO sub_projects (project_id, name)
SELECT p.id, v.name FROM (VALUES
    ('IAG Core Platform', 'Backend Services'),
    ('IAG Core Platform', 'Frontend UI'),
    ('IAG Client Rollout', 'Phase 1 Rollout'),
    ('IAG Client Rollout', 'Phase 2 Rollout'),
    ('PSG Internal Tools', 'Reporting Dashboard'),
    ('PSG Internal Tools', 'Admin Console'),
    ('PSG Client Delivery', 'Onsite Support'),
    ('PCS Support Desk', 'L1 Support'),
    ('PCS Support Desk', 'L2 Support'),
    ('PCS Migration Project', 'Data Migration'),
    ('PCS Migration Project', 'Cutover Planning')
) AS v(project_name, name)
JOIN projects p ON p.name = v.project_name
WHERE NOT EXISTS (SELECT 1 FROM sub_projects sp WHERE sp.project_id = p.id AND sp.name = v.name);

-- Real bug found live: this file used to also insert a fictional
-- "harish.k" employee with manager_id = 'dhilip.s' to give My Team/
-- Approval something to show — but dhilip.s's real org data is
-- harishbabu.suresh as RM, with NO reportees of dhilip.s's own. That
-- fake row made dhilip.s falsely appear as a manager (is_manager=True,
-- "My Team" toggle rendering) in the Reports page and everywhere else
-- manager status is checked. Removed entirely, along with harish.k's
-- trips/approvals below — real DB rows for harish.k were also deleted
-- directly (trip_approvals -> trips -> employees, in that FK order).

-- Trips for dhilip.s across every My Trips tab.
INSERT INTO trips (trip_number, trip_name, employee_id, traveller_name, arrival_city, departure_date, request_date, status, region)
SELECT * FROM (VALUES
    ('T200001', 'Bengaluru Client Visit', 'dhilip.s', '32289-DHILIP SUBRAMANIAN', 'India-Bengaluru', '2026-08-05'::date, '2026-07-20'::date, 'ONGOING', 'South'),
    ('T200002', 'Chennai Product Demo', 'dhilip.s', '32289-DHILIP SUBRAMANIAN', 'India-Chennai', '2026-06-10'::date, '2026-06-01'::date, 'COMPLETED', 'South'),
    ('T200003', 'Delhi Bid Participation', 'dhilip.s', '32289-DHILIP SUBRAMANIAN', 'India-Delhi', '2026-05-15'::date, '2026-05-01'::date, 'CANCELLED', 'South'),
    ('T200004', 'Pune Onsite Deputation', 'dhilip.s', '32289-DHILIP SUBRAMANIAN', 'India-Pune', '2026-09-01'::date, '2026-07-15'::date, 'DRAFT', 'South'),
    ('T200005', 'Mumbai KGISL Event', 'dhilip.s', '32289-DHILIP SUBRAMANIAN', 'India-Mumbai', '2026-08-20'::date, '2026-07-18'::date, 'AWAITING_BUDGET', 'South')
) AS v
WHERE EXISTS (SELECT 1 FROM employees WHERE employee_id = 'dhilip.s')
ON CONFLICT (trip_number) DO NOTHING;

-- Expenses for dhilip.s across every Expenses tab.
INSERT INTO expenses (expense_no, employee_id, expense_date, pl_category, category, currency, amount, status, program, practice_group, function, region, country, description)
SELECT * FROM (VALUES
    ('EXP-2001', 'dhilip.s', '2026-07-15'::date, 'Direct Cost', 'Travel', 'INR', 4500.00, 'UNTAGGED', '60625 - IAG COMMON INDIA', 'KGiSL-INDIA', 'IAG - INDIA', 'South', 'India-Coimbatore', 'Cab fare for client visit'),
    ('EXP-2002', 'dhilip.s', '2026-07-10'::date, 'Direct Cost', 'Food', 'INR', 1200.00, 'MY_REPORT', '60625 - IAG COMMON INDIA', 'KGiSL-INDIA', 'IAG - INDIA', 'South', 'India-Coimbatore', 'Team lunch during onsite visit'),
    ('EXP-2003', 'dhilip.s', '2026-07-05'::date, 'Indirect Cost', 'Accommodation', 'INR', 6800.00, 'PENDING_APPROVAL', '60625 - IAG COMMON INDIA', 'KGiSL-INDIA', 'IAG - INDIA', 'South', 'India-Coimbatore', 'Hotel stay for product demo trip'),
    ('EXP-2004', 'dhilip.s', '2026-06-28'::date, 'Capex', 'Miscellaneous', 'INR', 15000.00, 'AWAITING_BUDGET', '60625 - IAG COMMON INDIA', 'KGiSL-INDIA', 'IAG - INDIA', 'South', 'India-Coimbatore', 'Laptop accessory purchase for onsite work')
) AS v
WHERE EXISTS (SELECT 1 FROM employees WHERE employee_id = 'dhilip.s')
ON CONFLICT (expense_no) DO NOTHING;
