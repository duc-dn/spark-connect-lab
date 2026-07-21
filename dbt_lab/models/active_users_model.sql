{{ config(
    materialized='table'
) }}

select 
    user_id,
    user_name,
    created_at
from {{ source('sql_demo_source', 'active_users') }}
