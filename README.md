# Zippto Night Delivery Analytics

An end-to-end data analytics project evaluating the profitability of Zippto's night delivery service and the business impact of a free-delivery A/B experiment across Bengaluru, Mumbai, Gurugram and Hyderabad.

**Tools:** PostgreSQL | Python | Power BI | Google Colab | Git & GitHub

- [Live Power BI Dashboard](https://app.powerbi.com/view?r=eyJrIjoiZjgyZTJmYjAtYmFiNi00M2MyLTgzZDItMTNhYjgxZDk0NWU4IiwidCI6IjA3MTRkYjNkLTg4MmYtNDFjNC04NTc5LTMxNDZhZjVjMmFiYiJ9)
- [Original Dataset — Zippto Night Owl v1.1](https://d2ufls9ug2ki79.cloudfront.net/uploaded/1797833337810-zippto_night_owl_v1.1.zip)
- [GitHub Repository](https://github.com/Prathishkumar22/Zippto-Night-Delivery-Analytics)

## Business Problem

Zippto launched night delivery between 12:00 AM and 4:00 AM IST and introduced a free-delivery experiment to encourage customer adoption. This project investigates two key questions:

- Is night delivery profitable after accounting for rider, packaging and store operating costs?
- Does free delivery increase customer demand without negatively affecting profitability?

## Dataset Overview

| Attribute | Details |
|---|---|
| Analysis period | 3 August – 22 November 2026 (16 weeks) |
| Experiment period | 28 September – 22 November 2026 (8 weeks) |
| Raw order records | 340,249 |
| Cleaned delivered orders | 316,981 |
| Customers assigned to experiment | 42,000 |
| Stores / riders | 28 / 240 |
| Cities | Bengaluru, Mumbai, Gurugram, Hyderabad |

## Project Workflow

1. **Data quality and cleaning:** Imported raw data into PostgreSQL, standardized city names and converted UTC timestamps to IST. Removed 3,702 duplicate records, excluded test and cancelled orders, and reconciled refunds with original orders.
2. **Unit economics:** Calculated order-level revenue, variable costs, contribution margin, store-night operating costs and city-level break-even volumes.
3. **Business analysis:** Answered 12 business questions covering GMV, order demand, delivery performance, profitability, retention and refunds.
4. **A/B experiment:** Compared control and free-delivery groups using intention-to-treat analysis, randomization checks, hypothesis testing, confidence intervals and weekly novelty-effect analysis.
5. **Power BI dashboard:** Developed a star-schema reporting model and interactive dashboard to track business performance, city profitability, customer behaviour and experiment outcomes.
6. **Decision-making:** Produced an analytical report and a one-page CFO decision memo with evidence-based recommendations and limitations.

## Key Findings

| KPI | Result |
|---|---:|
| Post-launch delivered orders | 173,726 |
| Night delivered orders | 29,343 |
| Night share of orders | 16.89% |
| Post-launch net GMV | ₹9,51,21,024.41 |
| Night customer repeat rate | 85.72% |
| Day contribution margin per order | ₹97.17 |
| Night contribution margin per order | −₹21.52 |
| Total night contribution margin | −₹6,31,513.43 |

### Day vs. Night Performance (Post-Launch)

| Metric | Day | Night |
|---|---:|---:|
| Delivered orders | 144,383 | 29,343 |
| Average order value | ₹575.30 | ₹475.08 |
| On-time delivery | 66.58% | 80.31% |
| Refunded GMV rate | 1.81% | 2.72% |
| Contribution margin per order | ₹97.17 | −₹21.52 |

### City-Level Night Profitability

| City | Night orders | Contribution margin per order |
|---|---:|---:|
| Bengaluru | 10,070 | −₹1.77 |
| Mumbai | 8,973 | −₹9.41 |
| Gurugram | 5,239 | −₹50.65 |
| Hyderabad | 5,061 | −₹52.14 |

Bengaluru was closest to breaking even, while Hyderabad recorded the largest loss per night order.

## Free-Delivery A/B Experiment

| Metric | Control | Free delivery |
|---|---:|---:|
| Assigned customers | 20,902 | 21,098 |
| Night orders | 13,589 | 15,754 |
| Night orders per assigned customer | 0.6501 | 0.7467 |
| Variable margin per assigned customer | ₹40.30 | ₹27.82 |
| Contribution margin per assigned customer | −₹5.41 | −₹24.58 |

Free delivery increased night order frequency by **14.85%**, but reduced variable margin per assigned customer by **30.96%**. The order-frequency lift fell from 36.57% in week 1 to approximately zero in week 8.

The increase in frequency was statistically significant (Welch's t-test, p = 1.66 × 10⁻¹⁰), while the increase in conversion was not statistically significant. Higher order volume did not translate into higher profitability.

## Business Recommendations

- Discontinue blanket free delivery and test targeted promotions against a control group.
- Continue paid night delivery selectively, prioritizing Bengaluru and Mumbai.
- Review store operating costs and night schedules in Gurugram and Hyderabad.
- Investigate higher night refund rates and monitor contribution margin and retention before expansion.

## Repository Structure

```text
Zippto-Night-Delivery-Analytics/
├── Data/
│   ├── orders.csv
│   ├── customers.csv
│   ├── stores.csv
│   ├── riders.csv
│   ├── experiment_assignment.csv
│   ├── experiment_customers.csv
│   ├── cost_rider_by_hour.csv
│   └── cost_sheet.json
├── Sql/
│   ├── 01_database_setup.sql
│   ├── 02_data_quality_audit.sql
│   ├── 03_data_cleaning.sql
│   ├── 04_unit_economics.sql
│   ├── 05_business_questions.sql
│   ├── 06_experiment_analysis.sql
│   └── 07_power_bi_reporting.sql
├── python/
│   └── experiment_analysis.ipynb
└── README.md
```

## How to Run the Project

### 1. PostgreSQL

Clone the repository:

```bash
git clone https://github.com/Prathishkumar22/Zippto-Night-Delivery-Analytics.git
cd Zippto-Night-Delivery-Analytics
```

Create a PostgreSQL database named `zippto_analysis`, connect to it and execute `Sql/01_database_setup.sql`. Import the six source CSV files into their corresponding tables in the `staging` schema using pgAdmin or PostgreSQL's CSV import functionality. Use the header row and import blank fields as NULL.

| CSV | Staging table |
|---|---|
| orders.csv | staging.orders_raw |
| customers.csv | staging.customers_raw |
| stores.csv | staging.stores_raw |
| riders.csv | staging.riders_raw |
| experiment_assignment.csv | staging.experiment_assignment_raw |
| cost_rider_by_hour.csv | staging.cost_rider_by_hour_raw |

Run SQL scripts 02 through 07 in numerical order on the populated database. The cost assumptions from `cost_sheet.json` are defined in the unit economics script. Review the SQL results before proceeding.

### 2. Python Experiment Analysis

Export the following views from PostgreSQL as CSV files with headers using the SELECT statements in `Sql/06_experiment_analysis.sql`:

- `analytics.experiment_customers` → `experiment_customers.csv`
- `analytics.experiment_pre_launch` → `experiment_pre_launch.csv`
- `analytics.experiment_post_launch` → `experiment_post_launch.csv`
- `analytics.experiment_weekly` → `experiment_weekly.csv`

Place the exported CSV files in the notebook's working directory or upload them to Google Colab. Ensure the weekly export includes all 336,000 customer-week records.

Install the required Python libraries if needed:

```bash
pip install pandas numpy scipy statsmodels matplotlib seaborn jupyter
```

Open `python/experiment_analysis.ipynb` and run all cells.

### 3. Power BI

Connect Power BI Desktop to PostgreSQL and import the fact and dimension views from the `reporting` schema. The reporting model uses orders as the fact table, with customer, store, rider, date and hour dimensions.

View the published dashboard using the live Power BI link at the top of this README.

## Validation and Limitations

- All 12 business-question results were reconciled against the supplied data and final analytical report.
- The experiment measures the effect of free delivery, not the causal effect of launching night delivery.
- Long-term retention and possible demand cannibalization require further analysis.
- Break-even estimates assume unchanged variable margin and operating costs.

## Author

**Prathishkumar M**  
Data Analytics | PostgreSQL | Python | Power BI  
GitHub: [Prathishkumar22](https://github.com/Prathishkumar22)
