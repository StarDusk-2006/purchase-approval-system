-- Test data. REPLACE the telegram_id values with real IDs
-- (message @userinfobot on Telegram to get yours).
-- For solo testing you can use your own ID in every row, except that
-- telegram_id is UNIQUE, so use your ID on ONE employee and
-- create 2-3 extra Telegram accounts for the other roles if you want a realistic demo.

BEGIN;

INSERT INTO policy_config (rule_name, value, description) VALUES
 ('level1_max',            '2000',  'Costs below this go to level 1 (team lead)'),
 ('level2_max',            '10000', 'Costs below this (and >= level1_max) go to level 2 (dept manager)'),
 ('confidence_threshold',  '0.75',  'Below this the employee must confirm the interpretation'),
 ('duplicate_window_days', '7',     'Look-back window for duplicate detection'),
 ('max_clarification_rounds','3',   'Rounds of questions before the request is cancelled'),
 ('reminder_after_hours',  '24',    'Remind approver after this long'),
 ('escalate_after_hours',  '48',    'Escalate to next level after this long'),
 ('expire_after_days',     '7',     'Expire undecided requests after this long'),
 ('always_level2_categories','software_subscription,recurring', 'Categories that need level 2 or higher');

INSERT INTO department_budgets (department, monthly_limit) VALUES
 ('IT',        50000),
 ('Marketing', 30000),
 ('HR',        15000),
 ('Admin',     20000),
 ('Sales',     25000),
 ('Operations',40000);

INSERT INTO employees (telegram_id, name, department, role) VALUES
 (111111111, 'Test Employee (IT)',        'IT',        'employee'),
 (222222222, 'Test Employee (Marketing)', 'Marketing', 'employee'),
 (333333333, 'IT Team Lead',              'IT',        'team_lead'),
 (444444444, 'IT Manager',                'IT',        'dept_manager'),
 (555555555, 'Marketing Manager',         'Marketing', 'dept_manager'),
 (666666666, 'Finance Director',          'Finance',   'finance_director');

INSERT INTO approvers (employee_id, level, department, approval_limit)
SELECT id, 1, department, 2000   FROM employees WHERE role = 'team_lead';
INSERT INTO approvers (employee_id, level, department, approval_limit)
SELECT id, 2, department, 10000  FROM employees WHERE role = 'dept_manager';
INSERT INTO approvers (employee_id, level, department, approval_limit)
SELECT id, 3, NULL, NULL         FROM employees WHERE role = 'finance_director';

COMMIT;
