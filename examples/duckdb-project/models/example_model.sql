-- Simple model: generates sample data
select
    row_number() over () as id,
    'item_' || row_number() over () as name,
    round(random() * 100, 2) as value
from range(10) as t(n)
