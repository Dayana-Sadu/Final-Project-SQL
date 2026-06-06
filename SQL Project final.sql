Create database Customers_transactions;
USE Customers_transactions;
#Отключаем безопасный режим для этого окна
SET SQL_SAFE_UPDATES = 0;
#Запускаем обновление
Update customers SET Gender = NULL Where Gender = '';
#Возвращаем безопасность назад 
SET SQL_SAFE_UPDATES = 1;
SET SQL_SAFE_UPDATES = 0;
Update customers SET Age = NULL Where Age = '';
Alter table customers modify Age INT NULL;
SET SQL_SAFE_UPDATES = 1;

SELECT * FROM customers;

CREATE table Transactions 
(Date_new DATE,
Id_check INT,
ID_client INT,
Count_products DECIMAL (10,3),
Sum_payment DECIMAL (10,2));

DROP TABLE trasactions;

USE Customers_transactions;

LOAD DATA LOCAL INFILE "C:\\ProgramData\\MySQL\\MySQL Server 8.0\\Uploads\\FINAL TRANSACTIONS.csv"
INTO TABLE transactions 
FIELDS TERMINATED BY ',' 
LINES TERMINATED BY '\n' 
IGNORE 1 ROWS;

WITH filtered_tx AS (
     #Фильтруем транзакции по дате и приводим к первому числу месяца через DATE_FORMAT
    SELECT 
        id_client,
        id_check,
        Sum_payment,
        DATE_FORMAT(date_new, '%Y-%m-01') AS tx_month
    FROM transactions
    WHERE date_new >= '2015-06-01' AND date_new < '2016-06-01'
),
loyal_clients AS (
    #Отбираем только тех, у кого ровно 12 уникальных месяцев активности
    SELECT id_client
    FROM filtered_tx
    GROUP BY id_client
    HAVING COUNT(DISTINCT tx_month) = 12
)
#Считаем метрики для лояльных клиентов
SELECT 
    t.id_client,
    #Средний чек за период (Сумма / Количество уникальных чеков)
    SUM(t.Sum_payment) / COUNT(DISTINCT t.id_check) AS avg_check_yearly,
    #Средняя сумма покупок в месяц (Вся сумма / 12 месяцев)
    SUM(t.Sum_payment) / 12.0 AS avg_spending_per_month,
    #Общее количество операций за весь период
    COUNT(t.id_check) AS total_operations_count
FROM filtered_tx t
JOIN loyal_clients lc ON t.id_client = lc.id_client
GROUP BY t.id_client
ORDER BY t.id_client;

WITH monthly_aggregates AS (
    #Сводные показатели по каждому месяцу
    SELECT 
        DATE_FORMAT(date_new, '%Y-%m-01') AS month_date,
        COUNT(DISTINCT id_check) AS count_checks_month,
        SUM(Sum_payment) AS sum_payments_month,
        COUNT(DISTINCT id_client) AS active_clients_month
    FROM transactions
    WHERE date_new >= '2015-06-01' AND date_new < '2016-06-01'
    GROUP BY DATE_FORMAT(date_new, '%Y-%m-01')
)
#Расчёт средних показателей и долей от годовых значений
SELECT 
    month_date,
    #Средняя сумма чека в этот месяц
    sum_payments_month / count_checks_month AS avg_check_amount,
    #Количество операций в месяц
    count_checks_month AS total_operations_in_month,
    #Количество уникальных клиентов в месяце
    active_clients_month AS unique_clients_count,
    #Доля операций текущего месяца от общего количества за год (%)
    (count_checks_month * 100.0) / SUM(count_checks_month) OVER() AS share_of_total_operations_pct,
    #Доля суммы текущего месяца от общей суммы за год (%)
    (sum_payments_month * 100.0) / SUM(sum_payments_month) OVER() AS share_of_total_revenue_pct
FROM monthly_aggregates
ORDER BY month_date;

WITH tx_gender_mapped AS (
    #Cоединяем таблицы и размечаем пол (заменяя пустоту на NA)
    SELECT 
        DATE_FORMAT(t.date_new, '%Y-%m-01') AS tx_month,
        COALESCE(NULLIF(c.Gender, ''), 'NA') AS gender_cleaned,
        COUNT(t.id_check) AS count_tx,
        SUM(t.Sum_payment) AS sum_tx
    FROM transactions t
    LEFT JOIN customers c ON t.id_client = c.Id_client
    WHERE t.date_new >= '2015-06-01' AND t.date_new < '2016-06-01'
    GROUP BY DATE_FORMAT(t.date_new, '%Y-%m-01'), COALESCE(NULLIF(c.Gender, ''), 'NA')
),
monthly_totals AS (
    #Считаем общие итоги месяца для вычисления процентов
    SELECT 
        tx_month,
        SUM(count_tx) AS total_month_tx,
        SUM(sum_tx) AS total_month_sum
    FROM tx_gender_mapped
    GROUP BY tx_month
)
#Собираем финальный вид с долями
SELECT 
    g.tx_month,
    #соотношение количества операций по полам в рамках месяца
    MAX(CASE WHEN g.gender_cleaned = 'M' THEN (g.count_tx * 100.0) / t.total_month_tx END) AS pct_operations_M,
    MAX(CASE WHEN g.gender_cleaned = 'F' THEN (g.count_tx * 100.0) / t.total_month_tx END) AS pct_operations_F,
    MAX(CASE WHEN g.gender_cleaned = 'NA' THEN (g.count_tx * 100.0) / t.total_month_tx END) AS pct_operations_NA,
    
    #Доля затрат (денег) по полам в рамках месяца
    MAX(CASE WHEN g.gender_cleaned = 'M' THEN (g.sum_tx * 100.0) / t.total_month_sum END) AS spending_share_M_pct,
    MAX(CASE WHEN g.gender_cleaned = 'F' THEN (g.sum_tx * 100.0) / t.total_month_sum END) AS spending_share_F_pct,
    MAX(CASE WHEN g.gender_cleaned = 'NA' THEN (g.sum_tx * 100.0) / t.total_month_sum END) AS spending_share_NA_pct
FROM tx_gender_mapped g
JOIN monthly_totals t ON g.tx_month = t.tx_month
GROUP BY g.tx_month
ORDER BY g.tx_month;

WITH age_segmentation AS (
    #Шаг 1: Математически группируем возраст по 10 лет
    SELECT 
        Id_client,
        CASE 
            WHEN Age IS NULL THEN 'NA'
            ELSE CONCAT(FLOOR(Age / 10.0) * 10, '-', (FLOOR(Age / 10.0) * 10) + 9)
        END AS age_group
    FROM customers
),
tx_with_age_groups AS (
    #Шаг 2: Объединяем транзакции с возрастными группами и определяем квартал в MySQL
    SELECT 
        g.age_group,
        t.id_check,
        t.Sum_payment,
        QUARTER(t.date_new) AS tx_quarter
    FROM transactions t
    LEFT JOIN age_segmentation g ON t.id_client = g.Id_client
    WHERE t.date_new >= '2015-06-01' AND t.date_new < '2016-06-01'
),
yearly_group_totals AS (
    #Шаг 3: Считаем базовые итоги за год для каждой возрастной когорты
    SELECT 
        age_group,
        SUM(Sum_payment) AS yearly_sum,
        COUNT(id_check) AS yearly_operations_count
    FROM tx_with_age_groups
    GROUP BY age_group
),
quarterly_group_metrics AS (
    #Шаг 4: Считаем показатели внутри каждого квартала
    SELECT 
        age_group,
        tx_quarter,
        AVG(Sum_payment) AS avg_check_quarter,
        COUNT(id_check) AS operations_quarter,
        SUM(Sum_payment) AS sum_quarter
    FROM tx_with_age_groups
    GROUP BY age_group, tx_quarter
)
#Шаг 5: Соединяем годовые и квартальные данные в одну таблицу
SELECT 
    y.age_group,
    y.yearly_sum AS total_sum_for_entire_period,
    y.yearly_operations_count AS total_operations_for_entire_period,
    q.tx_quarter AS quarter,
    q.avg_check_quarter AS avg_check_in_quarter,
    #% количества операций квартала от общего числа операций этой группы за год
    (q.operations_quarter * 100.0) / y.yearly_operations_count AS pct_operations_of_group_yearly,
    #% суммы затрат квартала от общей суммы затрат этой группы за год
    (q.sum_quarter * 100.0) / y.yearly_sum AS pct_sum_of_group_yearly
FROM yearly_group_totals y
JOIN quarterly_group_metrics q ON y.age_group = q.age_group
ORDER BY y.age_group, q.tx_quarter;