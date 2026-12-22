-- Model that references the first model and uses a dbt-utils macro
-- dbt_utils.generate_surrogate_key creates a hash from multiple columns
select
    {{ dbt_utils.generate_surrogate_key(['id', 'name']) }} as record_key,
    id,
    name,
    value,
    case when value > 50 then 'high' else 'low' end as category
from {{ ref('example_model') }}
