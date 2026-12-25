## Event 1
```sql
EXPLAIN ANALYZE SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1 AND "orders"."created_at" BETWEEN '2026-11-25 17:31:32.299687' AND '2026-12-25 17:31:32.300095' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)
```

### Run 1
```
                                                                                                     QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
 GroupAggregate  (cost=15025.20..15196.00 rows=7591 width=36) (actual time=237.374..238.585 rows=31 loops=1)
   Group Key: (date(created_at))
   ->  Sort  (cost=15025.20..15044.18 rows=7591 width=12) (actual time=237.301..237.785 rows=7388 loops=1)
         Sort Key: (date(created_at))
         Sort Method: quicksort  Memory: 481kB
         ->  Bitmap Heap Scan on orders  (cost=1158.32..14535.96 rows=7591 width=12) (actual time=8.579..233.658 rows=7388 loops=1)
               Recheck Cond: (event_id = 1)
               Filter: ((created_at >= '2026-11-25 17:31:32.299687'::timestamp without time zone) AND (created_at <= '2026-12-25 17:31:32.300095'::timestamp without time zone) AND ((status)::text = 'paid'::text))
               Rows Removed by Filter: 92419
               Heap Blocks: exact=11363
               ->  Bitmap Index Scan on index_orders_on_event_id  (cost=0.00..1156.42 rows=99733 width=0) (actual time=6.723..6.723 rows=99807 loops=1)
                     Index Cond: (event_id = 1)
 Planning Time: 1.448 ms
 Execution Time: 238.934 ms
(14 rows)
```

### Run 2

```
                                                                                                     QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
 GroupAggregate  (cost=15025.20..15196.00 rows=7591 width=36) (actual time=43.488..44.826 rows=31 loops=1)
   Group Key: (date(created_at))
   ->  Sort  (cost=15025.20..15044.18 rows=7591 width=12) (actual time=43.459..44.035 rows=7388 loops=1)
         Sort Key: (date(created_at))
         Sort Method: quicksort  Memory: 481kB
         ->  Bitmap Heap Scan on orders  (cost=1158.32..14535.96 rows=7591 width=12) (actual time=5.759..42.118 rows=7388 loops=1)
               Recheck Cond: (event_id = 1)
               Filter: ((created_at >= '2026-11-25 17:31:32.299687'::timestamp without time zone) AND (created_at <= '2026-12-25 17:31:32.300095'::timestamp without time zone) AND ((status)::text = 'paid'::text))
               Rows Removed by Filter: 92419
               Heap Blocks: exact=11363
               ->  Bitmap Index Scan on index_orders_on_event_id  (cost=0.00..1156.42 rows=99733 width=0) (actual time=4.000..4.000 rows=99807 loops=1)
                     Index Cond: (event_id = 1)
 Planning Time: 0.136 ms
 Execution Time: 45.094 ms
(14 rows)
```

### Run 3
```
                                                                                                     QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
 GroupAggregate  (cost=15025.20..15196.00 rows=7591 width=36) (actual time=60.959..62.182 rows=31 loops=1)
   Group Key: (date(created_at))
   ->  Sort  (cost=15025.20..15044.18 rows=7591 width=12) (actual time=60.928..61.439 rows=7388 loops=1)
         Sort Key: (date(created_at))
         Sort Method: quicksort  Memory: 481kB
         ->  Bitmap Heap Scan on orders  (cost=1158.32..14535.96 rows=7591 width=12) (actual time=5.848..59.472 rows=7388 loops=1)
               Recheck Cond: (event_id = 1)
               Filter: ((created_at >= '2026-11-25 17:31:32.299687'::timestamp without time zone) AND (created_at <= '2026-12-25 17:31:32.300095'::timestamp without time zone) AND ((status)::text = 'paid'::text))
               Rows Removed by Filter: 92419
               Heap Blocks: exact=11363
               ->  Bitmap Index Scan on index_orders_on_event_id  (cost=0.00..1156.42 rows=99733 width=0) (actual time=4.106..4.106 rows=99807 loops=1)
                     Index Cond: (event_id = 1)
 Planning Time: 0.163 ms
 Execution Time: 62.467 ms
(14 rows)
```

## Event 1000
```sql
EXPLAIN ANALYZE SELECT SUM("orders"."amount_cents") AS "sum_amount_cents", DATE(created_at) AS "date_created_at" FROM "orders" WHERE "orders"."event_id" = 1000 AND "orders"."created_at" BETWEEN '2026-11-25 17:31:32.299687' AND '2026-12-25 17:31:32.300095' AND "orders"."status" = 'paid' GROUP BY DATE(created_at) ORDER BY DATE(created_at)
```

### Run 1
```
                                                                                                     QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
 GroupAggregate  (cost=1952.06..1953.07 rows=45 width=36) (actual time=1.080..1.088 rows=15 loops=1)
   Group Key: (date(created_at))
   ->  Sort  (cost=1952.06..1952.17 rows=45 width=12) (actual time=1.073..1.074 rows=21 loops=1)
         Sort Key: (date(created_at))
         Sort Method: quicksort  Memory: 25kB
         ->  Bitmap Heap Scan on orders  (cost=8.91..1950.83 rows=45 width=12) (actual time=0.236..1.057 rows=21 loops=1)
               Recheck Cond: (event_id = 1000)
               Filter: ((created_at >= '2026-11-25 17:31:32.299687'::timestamp without time zone) AND (created_at <= '2026-12-25 17:31:32.300095'::timestamp without time zone) AND ((status)::text = 'paid'::text))
               Rows Removed by Filter: 317
               Heap Blocks: exact=332
               ->  Bitmap Index Scan on index_orders_on_event_id  (cost=0.00..8.89 rows=596 width=0) (actual time=0.180..0.180 rows=338 loops=1)
                     Index Cond: (event_id = 1000)
 Planning Time: 0.114 ms
 Execution Time: 1.262 ms
(14 rows)

```
### Run 2
```
                                                                                                     QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
 GroupAggregate  (cost=1952.06..1953.07 rows=45 width=36) (actual time=0.823..0.832 rows=15 loops=1)
   Group Key: (date(created_at))
   ->  Sort  (cost=1952.06..1952.17 rows=45 width=12) (actual time=0.816..0.817 rows=21 loops=1)
         Sort Key: (date(created_at))
         Sort Method: quicksort  Memory: 25kB
         ->  Bitmap Heap Scan on orders  (cost=8.91..1950.83 rows=45 width=12) (actual time=0.092..0.803 rows=21 loops=1)
               Recheck Cond: (event_id = 1000)
               Filter: ((created_at >= '2026-11-25 17:31:32.299687'::timestamp without time zone) AND (created_at <= '2026-12-25 17:31:32.300095'::timestamp without time zone) AND ((status)::text = 'paid'::text))
               Rows Removed by Filter: 317
               Heap Blocks: exact=332
               ->  Bitmap Index Scan on index_orders_on_event_id  (cost=0.00..8.89 rows=596 width=0) (actual time=0.040..0.041 rows=338 loops=1)
                     Index Cond: (event_id = 1000)
 Planning Time: 0.134 ms
 Execution Time: 0.890 ms
(14 rows)

```
### Run 3
```
                                                                                                     QUERY PLAN
---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
 GroupAggregate  (cost=1952.06..1953.07 rows=45 width=36) (actual time=0.835..0.844 rows=15 loops=1)
   Group Key: (date(created_at))
   ->  Sort  (cost=1952.06..1952.17 rows=45 width=12) (actual time=0.823..0.824 rows=21 loops=1)
         Sort Key: (date(created_at))
         Sort Method: quicksort  Memory: 25kB
         ->  Bitmap Heap Scan on orders  (cost=8.91..1950.83 rows=45 width=12) (actual time=0.125..0.808 rows=21 loops=1)
               Recheck Cond: (event_id = 1000)
               Filter: ((created_at >= '2026-11-25 17:31:32.299687'::timestamp without time zone) AND (created_at <= '2026-12-25 17:31:32.300095'::timestamp without time zone) AND ((status)::text = 'paid'::text))
               Rows Removed by Filter: 317
               Heap Blocks: exact=332
               ->  Bitmap Index Scan on index_orders_on_event_id  (cost=0.00..8.89 rows=596 width=0) (actual time=0.062..0.062 rows=338 loops=1)
                     Index Cond: (event_id = 1000)
 Planning Time: 0.173 ms
 Execution Time: 0.989 ms
(14 rows)

```
