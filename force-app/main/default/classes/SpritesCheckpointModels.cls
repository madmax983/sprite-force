/**
 * @description Models of the checkpoint operations.
 */
public with sharing class SpritesCheckpointModels {
    /** @description Event type `info`. */
    public static final String EVENT_INFO = 'info';
    /** @description Event type `error`. */
    public static final String EVENT_ERROR = 'error';
    /** @description Event type `complete`. */
    public static final String EVENT_COMPLETE = 'complete';
    /** @description Event type `keepalive`. */
    public static final String EVENT_KEEPALIVE = 'keepalive';

    /**
     * @description A checkpoint.
     */
    public class Checkpoint {
        /** @description Checkpoint ID. */
        public String id;
        /** @description User comment, or null. */
        public String comment;
        /** @description Creation time. */
        public Datetime createTime;
        /** @description Blank when healthy. `mount_failed` when unhealthy. */
        public String health;
        /** @description Parent versions. Only on `getCheckpoint`. */
        public List<String> history;
        /** @description True if the system made the checkpoint. */
        public Boolean isAuto;
        /** @description Parent checkpoint ID, or null. */
        public String sourceId;
        /** @description The full JSON map. */
        public Map<String, Object> raw;

        /**
         * @description Reads a checkpoint from JSON.
         * @param m The JSON map.
         */
        public Checkpoint(Map<String, Object> m) {
            raw = m;
            id = SpritesJson.getString(m, 'id');
            comment = SpritesJson.getString(m, 'comment');
            createTime = SpritesJson.getDatetime(m, 'create_time');
            health = SpritesJson.getString(m, 'health');
            history = SpritesJson.getStringList(m, 'history');
            isAuto = SpritesJson.getBoolean(m, 'is_auto');
            sourceId = SpritesJson.getString(m, 'source_id');
        }

        /** @description Tells if the checkpoint is healthy. @return True if health is blank. */
        public Boolean isHealthy() {
            return String.isBlank(health);
        }
    }

    /**
     * @description One progress event of a create or restore stream.
     */
    public class CheckpointEvent {
        /** @description `info`, `error`, or `complete`. */
        public String type;
        /** @description Status message, for `info` and `complete`. */
        public String data;
        /** @description Error text, for `error`. */
        public String error;
        /** @description Error code, for `error`. */
        public String code;
        /** @description Event time. */
        public Datetime eventTime;
        /** @description The full JSON map. */
        public Map<String, Object> raw;

        /**
         * @description Reads an event from JSON.
         * @param m The JSON map.
         */
        public CheckpointEvent(Map<String, Object> m) {
            raw = m;
            type = SpritesJson.getString(m, 'type');
            data = SpritesJson.getString(m, 'data');
            error = SpritesJson.getString(m, 'error');
            code = SpritesJson.getString(m, 'code');
            eventTime = SpritesJson.getDatetime(m, 'time');
        }
    }

    /**
     * @description Events of a create or restore stream. Keepalive events are removed.
     */
    public class CheckpointResult {
        /** @description Events, in order. */
        public List<CheckpointEvent> events;

        /**
         * @description Makes the result from stream events.
         * @param maps The event maps.
         */
        public CheckpointResult(List<Map<String, Object>> maps) {
            events = new List<CheckpointEvent>();
            for (Map<String, Object> m : maps) {
                events.add(new CheckpointEvent(m));
            }
        }

        /** @description Tells if the stream has a `complete` event. @return True if complete. */
        public Boolean isComplete() {
            return getCompleteEvent() != null;
        }

        /** @description Gives the message of the last `complete` event. @return The message, or null. */
        public String getCompleteMessage() {
            CheckpointEvent event = getCompleteEvent();
            return event == null ? null : event.data;
        }

        private CheckpointEvent getCompleteEvent() {
            for (Integer i = events.size() - 1; i >= 0; i--) {
                if (events[i].type == EVENT_COMPLETE) {
                    return events[i];
                }
            }
            return null;
        }
    }

    /**
     * @description Filters of `listCheckpoints`.
     */
    public class ListCheckpointsRequest {
        /** @description Include automatic checkpoints. */
        public Boolean includeAuto;
        /** @description Include unhealthy checkpoints. */
        public Boolean includeUnhealthy;
    }
}
