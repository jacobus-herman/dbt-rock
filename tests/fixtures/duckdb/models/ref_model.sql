-- Tests ref() resolution between models
select id, name from {{ ref('smoke_model') }}
