/**
 * @description Models of the usage operations.
 */
public with sharing class SpritesUsageModels {
    /** @description Group usage by sprite. */
    public static final String GROUP_BY_SPRITE = 'sprite';

    /**
     * @description Settings of `getUsage` and `getSpriteUsage`.
     */
    public class UsageRequest {
        /** @description Start time (included). Required. */
        public Datetime startTime;
        /** @description End time (not included). API default: now. */
        public Datetime endTime;
        /** @description Bucket size, for example `1h` or `auto`. Null gives one total. */
        public String interval;
        /** @description `sprite` for a breakdown by sprite. Only for `getUsage`. */
        public String groupBy;

        /**
         * @description Makes a request.
         * @param startTime Start time.
         */
        public UsageRequest(Datetime startTime) {
            this.startTime = startTime;
        }

        /** @description Sets the end time. @param endTime End time. @return This request. */
        public UsageRequest withEndTime(Datetime endTime) {
            this.endTime = endTime;
            return this;
        }

        /** @description Sets the bucket size. @param interval Bucket size. @return This request. */
        public UsageRequest withInterval(String interval) {
            this.interval = interval;
            return this;
        }

        /** @description Sets the grouping. @param groupBy Grouping. @return This request. */
        public UsageRequest withGroupBy(String groupBy) {
            this.groupBy = groupBy;
            return this;
        }
    }

    /**
     * @description Usage in one time bucket.
     */
    public class UsageBucket {
        /** @description Bucket start (UTC). */
        public Datetime startTime;
        /** @description Bucket end (UTC). */
        public Datetime endTime;
        /** @description Sprite reference, for sprite queries. */
        public String spriteRef;
        /** @description CPU seconds. */
        public Decimal cpuTimeSec;
        /** @description Hot storage byte-seconds. */
        public Decimal hotStorageByteSec;
        /** @description Bytes sent. */
        public Decimal networkEgressBytes;
        /** @description Bytes received. */
        public Decimal networkIngressBytes;
        /** @description Reserved memory byte-seconds. */
        public Decimal reservedMemoryByteSec;
        /** @description Storage byte-seconds. */
        public Decimal storageByteSec;
        /** @description Storage delete requests. */
        public Decimal storageDeleteRequests;
        /** @description Storage bytes out. */
        public Decimal storageEgressBytes;
        /** @description Storage bytes in. */
        public Decimal storageIngressBytes;
        /** @description Storage read requests. */
        public Decimal storageReadRequests;
        /** @description Storage request attempts. */
        public Decimal storageRequestAttempts;
        /** @description Storage write requests. */
        public Decimal storageWriteRequests;
        /** @description Hibernation image byte-seconds, or null. */
        public Decimal suspendStorageByteSec;
        /** @description Last observation time, or null. */
        public Datetime lastRecordedAt;
        /** @description The full JSON map. */
        public Map<String, Object> raw;

        /**
         * @description Reads a bucket from JSON.
         * @param m The JSON map.
         */
        public UsageBucket(Map<String, Object> m) {
            raw = m;
            startTime = SpritesJson.getDatetime(m, 'start');
            endTime = SpritesJson.getDatetime(m, 'end');
            spriteRef = SpritesJson.getString(m, 'sprite_ref');
            cpuTimeSec = SpritesJson.getDecimal(m, 'cpu_time_sec');
            hotStorageByteSec = SpritesJson.getDecimal(m, 'hot_storage_byte_sec');
            networkEgressBytes = SpritesJson.getDecimal(m, 'network_egress_bytes');
            networkIngressBytes = SpritesJson.getDecimal(m, 'network_ingress_bytes');
            reservedMemoryByteSec = SpritesJson.getDecimal(m, 'reserved_memory_byte_sec');
            storageByteSec = SpritesJson.getDecimal(m, 'storage_byte_sec');
            storageDeleteRequests = SpritesJson.getDecimal(m, 'storage_delete_requests');
            storageEgressBytes = SpritesJson.getDecimal(m, 'storage_egress_bytes');
            storageIngressBytes = SpritesJson.getDecimal(m, 'storage_ingress_bytes');
            storageReadRequests = SpritesJson.getDecimal(m, 'storage_read_requests');
            storageRequestAttempts = SpritesJson.getDecimal(m, 'storage_request_attempts');
            storageWriteRequests = SpritesJson.getDecimal(m, 'storage_write_requests');
            suspendStorageByteSec = SpritesJson.getDecimal(m, 'suspend_storage_byte_sec');
            lastRecordedAt = SpritesJson.getDatetime(m, 'last_recorded_at');
        }
    }

    /**
     * @description Result of `getUsage` and `getSpriteUsage`.
     */
    public class UsageReport {
        /** @description Start (UTC). */
        public Datetime startTime;
        /** @description End (UTC). */
        public Datetime endTime;
        /** @description Bucket size, or null for one total. */
        public String interval;
        /** @description True when the period is not fully settled. */
        public Boolean partial;
        /** @description Buckets. Never null. */
        public List<UsageBucket> buckets;
        /** @description The full JSON map. */
        public Map<String, Object> raw;

        /**
         * @description Reads a report from JSON.
         * @param m The JSON map.
         */
        public UsageReport(Map<String, Object> m) {
            raw = m;
            startTime = SpritesJson.getDatetime(m, 'start');
            endTime = SpritesJson.getDatetime(m, 'end');
            interval = SpritesJson.getString(m, 'interval');
            partial = SpritesJson.getBoolean(m, 'partial');
            buckets = new List<UsageBucket>();
            for (Map<String, Object> item : SpritesJson.getMapListOrEmpty(m, 'usage')) {
                buckets.add(new UsageBucket(item));
            }
        }
    }

    /**
     * @description Result of `listUsageSprites`.
     */
    public class UsageSprites {
        /** @description Start (UTC). */
        public Datetime startTime;
        /** @description End (UTC). */
        public Datetime endTime;
        /** @description Sprite references with usage, deleted sprites included. */
        public List<String> spriteRefs;

        /**
         * @description Reads the result from JSON.
         * @param m The JSON map.
         */
        public UsageSprites(Map<String, Object> m) {
            startTime = SpritesJson.getDatetime(m, 'start');
            endTime = SpritesJson.getDatetime(m, 'end');
            spriteRefs = SpritesJson.getStringList(m, 'sprite_refs');
        }
    }
}
