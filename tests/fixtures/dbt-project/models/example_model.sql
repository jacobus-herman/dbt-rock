-- Simple model: generates a sequence of numbers
select
    row_number() over () as id,
    'item_' || row_number() over () as name,
    random() * 100 as value
from range(10) as t(n)
