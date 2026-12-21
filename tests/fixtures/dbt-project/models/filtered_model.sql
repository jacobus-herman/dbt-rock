-- Model that references the first model (tests ref() resolution)
select
    id,
    name,
    round(value, 2) as rounded_value
from {{ ref('example_model') }}
where value > 50
