{{ config(
    materialized='incremental',
    unique_key=['orderkey', 'linenumber'],
    incremental_strategy='merge',
    file_format='iceberg',
    schema='tpch_demo'
) }}

with source_data as (
    select * 
    from {{ source('tpch_demo_source', 'lineitem_partitioned') }}
    
    {% if is_incremental() %}
      -- Chỉ lấy các dữ liệu mới xuất hiện sau ngày vận chuyển (shipdate) lớn nhất hiện tại
      where shipdate > (select max(shipdate) from {{ this }})
    {% endif %}
),

transformed as (
    select
        orderkey,
        partkey,
        suppkey,
        linenumber,
        quantity,
        extendedprice,
        discount,
        tax,
        -- Tính giá sau khi đã chiết khấu (Net Price)
        extendedprice * (1 - discount) as net_price,
        -- Tính tổng số tiền (bao gồm thuế)
        (extendedprice * (1 - discount)) * (1 + tax) as total_charge,
        -- Phân loại đơn hàng dựa trên số lượng
        case 
            when quantity > 30 then 'Large Order'
            when quantity > 10 then 'Medium Order'
            else 'Small Order'
        end as order_size_category,
        returnflag,
        linestatus,
        shipdate,
        shipmode
    from source_data
    where quantity > 10
)

select * from transformed
