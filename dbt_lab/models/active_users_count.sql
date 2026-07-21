{{ config(
    materialized='view'
) }}

select 
    count(*) as total_active_users,
    current_timestamp() as calculated_at
from {{ ref('active_users_model') }}
