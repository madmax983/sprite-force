/**
 * @description JSON helpers. They read untyped maps, NDJSON, and ISO 8601 dates.
 */
public with sharing class SpritesJson {
    private static final Long INTEGER_MAX = 2147483647L;
    private static final Decimal LONG_MAX = Decimal.valueOf('9223372036854775807');
    private static final Pattern ISO_DATETIME = Pattern.compile(
        '^(\\d{4})-(\\d{2})-(\\d{2})[Tt ](\\d{2}):(\\d{2}):(\\d{2})(?:\\.(\\d{1,9}))?([Zz]|[+-]\\d{2}:?\\d{2})$'
    );

    /**
     * @description Parses a JSON object.
     * @param body JSON text.
     * @return The map.
     */
    public static Map<String, Object> parseObject(String body) {
        Object value = parse(body);
        if (!(value instanceof Map<String, Object>)) {
            throw new SpritesException('Sprites: expected a JSON object in the response.');
        }
        return (Map<String, Object>) value;
    }

    /**
     * @description Parses a JSON array. Blank text and `null` give an empty list.
     * @param body JSON text.
     * @return The list.
     */
    public static List<Object> parseArray(String body) {
        if (String.isBlank(body)) {
            return new List<Object>();
        }
        Object value = parse(body);
        if (value == null) {
            return new List<Object>();
        }
        if (!(value instanceof List<Object>)) {
            throw new SpritesException('Sprites: expected a JSON array in the response.');
        }
        return (List<Object>) value;
    }

    /**
     * @description Parses NDJSON. Skips blank lines and `keepalive` events.
     * @param body NDJSON text.
     * @return The events, in order.
     */
    public static List<Map<String, Object>> parseNdjson(String body) {
        List<Map<String, Object>> events = new List<Map<String, Object>>();
        if (String.isBlank(body)) {
            return events;
        }
        // Do not use split(). A regex split can hit the Apex regex limit on large bodies.
        Integer size = body.length();
        Integer start = 0;
        Integer lineNumber = 0;
        while (start < size) {
            Integer stop = body.indexOf('\n', start);
            if (stop == -1) {
                stop = size;
            }
            String line = body.substring(start, stop).trim();
            start = stop + 1;
            lineNumber++;
            if (line.length() == 0) {
                continue;
            }
            Object value;
            try {
                value = JSON.deserializeUntyped(line);
            } catch (JSONException e) {
                throw new SpritesException('Sprites: bad NDJSON on line ' + lineNumber + '.', e);
            }
            if (!(value instanceof Map<String, Object>)) {
                throw new SpritesException('Sprites: bad NDJSON on line ' + lineNumber + '.');
            }
            Map<String, Object> event = (Map<String, Object>) value;
            if (!'keepalive'.equals(event.get('type'))) {
                events.add(event);
            }
        }
        return events;
    }

    /**
     * @description Reads a value as text. Numbers and Booleans become text.
     * @param m The map. Can be null.
     * @param key The key.
     * @return The text, or null.
     */
    public static String getString(Map<String, Object> m, String key) {
        Object value = m == null ? null : m.get(key);
        return value == null ? null : String.valueOf(value);
    }

    /**
     * @description Reads a value as an Integer.
     * @param m The map. Can be null.
     * @param key The key.
     * @return The Integer, or null.
     */
    public static Integer getInteger(Map<String, Object> m, String key) {
        Long value = getLong(m, key);
        if (value != null && (value > INTEGER_MAX || value < -INTEGER_MAX - 1)) {
            throw new SpritesException('Sprites: field ' + key + ' is too large for an Integer.');
        }
        return value == null ? null : value.intValue();
    }

    /**
     * @description Reads a value as a Long.
     * @param m The map. Can be null.
     * @param key The key.
     * @return The Long, or null.
     */
    public static Long getLong(Map<String, Object> m, String key) {
        Decimal value = getDecimal(m, key);
        if (value != null && (value > LONG_MAX || value < -LONG_MAX - 1)) {
            throw new SpritesException('Sprites: field ' + key + ' is too large for a Long.');
        }
        return value == null ? null : value.longValue();
    }

    /**
     * @description Reads a value as a Decimal.
     * @param m The map. Can be null.
     * @param key The key.
     * @return The Decimal, or null.
     */
    public static Decimal getDecimal(Map<String, Object> m, String key) {
        Object value = m == null ? null : m.get(key);
        if (value == null) {
            return null;
        }
        if (value instanceof Integer) {
            return (Integer) value;
        }
        if (value instanceof Long) {
            return (Long) value;
        }
        if (value instanceof Decimal) {
            return (Decimal) value;
        }
        if (value instanceof String) {
            try {
                return Decimal.valueOf((String) value);
            } catch (TypeException e) {
                throw new SpritesException('Sprites: field ' + key + ' is not a number.', e);
            }
        }
        throw new SpritesException('Sprites: field ' + key + ' is not a number.');
    }

    /**
     * @description Reads a value as a Boolean.
     * @param m The map. Can be null.
     * @param key The key.
     * @return The Boolean, or null.
     */
    public static Boolean getBoolean(Map<String, Object> m, String key) {
        Object value = m == null ? null : m.get(key);
        if (value == null) {
            return null;
        }
        if (value instanceof Boolean) {
            return (Boolean) value;
        }
        return Boolean.valueOf(String.valueOf(value));
    }

    /**
     * @description Reads an ISO 8601 date and time.
     * @param m The map. Can be null.
     * @param key The key.
     * @return The Datetime, or null.
     */
    public static Datetime getDatetime(Map<String, Object> m, String key) {
        return parseDatetime(getString(m, key));
    }

    /**
     * @description Reads a JSON object.
     * @param m The map. Can be null.
     * @param key The key.
     * @return The map, or null if the value is not an object.
     */
    public static Map<String, Object> getMap(Map<String, Object> m, String key) {
        Object value = m == null ? null : m.get(key);
        return value instanceof Map<String, Object> ? (Map<String, Object>) value : null;
    }

    /**
     * @description Reads a JSON object of text values.
     * @param m The map. Can be null.
     * @param key The key.
     * @return The map, or null if the value is not an object.
     */
    public static Map<String, String> getStringMap(Map<String, Object> m, String key) {
        Map<String, Object> source = getMap(m, key);
        if (source == null) {
            return null;
        }
        Map<String, String> result = new Map<String, String>();
        for (String k : source.keySet()) {
            result.put(k, getString(source, k));
        }
        return result;
    }

    /**
     * @description Reads a JSON array of text values.
     * @param m The map. Can be null.
     * @param key The key.
     * @return The list, or null if the value is not an array.
     */
    public static List<String> getStringList(Map<String, Object> m, String key) {
        Object value = m == null ? null : m.get(key);
        if (!(value instanceof List<Object>)) {
            return null;
        }
        List<String> result = new List<String>();
        for (Object item : (List<Object>) value) {
            result.add(item == null ? null : String.valueOf(item));
        }
        return result;
    }

    /**
     * @description Reads a JSON array of objects. Items that are not objects are skipped.
     * @param m The map. Can be null.
     * @param key The key.
     * @return The list, or null if the value is not an array.
     */
    public static List<Map<String, Object>> getMapList(Map<String, Object> m, String key) {
        Object value = m == null ? null : m.get(key);
        if (!(value instanceof List<Object>)) {
            return null;
        }
        return toMapList((List<Object>) value);
    }

    /**
     * @description Reads a JSON array of objects. A missing or null array gives an empty list.
     * @param m The map. Can be null.
     * @param key The key.
     * @return The list. Never null.
     */
    public static List<Map<String, Object>> getMapListOrEmpty(Map<String, Object> m, String key) {
        List<Map<String, Object>> result = getMapList(m, key);
        return result == null ? new List<Map<String, Object>>() : result;
    }

    /**
     * @description Keeps the objects of a list. Items that are not objects are skipped.
     * @param items The list. Can be null.
     * @return The objects. Never null.
     */
    public static List<Map<String, Object>> toMapList(List<Object> items) {
        List<Map<String, Object>> result = new List<Map<String, Object>>();
        if (items == null) {
            return result;
        }
        for (Object item : items) {
            if (item instanceof Map<String, Object>) {
                result.add((Map<String, Object>) item);
            }
        }
        return result;
    }

    /**
     * @description Parses ISO 8601 text. Accepts 0 to 9 fraction digits, and `Z` or an offset.
     * @param value The text.
     * @return The Datetime in UTC, or null if the text is not valid.
     */
    public static Datetime parseDatetime(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        Matcher m = ISO_DATETIME.matcher(value.trim());
        if (!m.matches()) {
            return null;
        }
        Integer year = Integer.valueOf(m.group(1));
        Integer month = Integer.valueOf(m.group(2));
        Integer day = Integer.valueOf(m.group(3));
        Integer hour = Integer.valueOf(m.group(4));
        Integer minute = Integer.valueOf(m.group(5));
        Integer second = Integer.valueOf(m.group(6));
        if (
            month < 1 ||
            month > 12 ||
            day < 1 ||
            day > Date.daysInMonth(year, month) ||
            hour > 23 ||
            minute > 59 ||
            second > 59
        ) {
            return null;
        }
        Long millis = Datetime.newInstanceGmt(year, month, day, hour, minute, second).getTime();
        String fraction = m.group(7);
        if (fraction != null) {
            millis += Integer.valueOf((fraction + '00').left(3));
        }
        String zone = m.group(8);
        if (!zone.equalsIgnoreCase('Z')) {
            Integer sign = zone.startsWith('-') ? -1 : 1;
            String digits = zone.substring(1).remove(':');
            Integer offsetMinutes = Integer.valueOf(digits.left(2)) * 60 + Integer.valueOf(digits.right(2));
            millis -= sign * offsetMinutes * 60000L;
        }
        return Datetime.newInstance(millis);
    }

    /**
     * @description Formats a Datetime as ISO 8601 UTC text, for example `2026-01-09T10:20:30Z`.
     * @param value The Datetime.
     * @return The text, or null.
     */
    public static String formatDatetime(Datetime value) {
        return value == null ? null : value.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
    }

    /**
     * @description Puts a value in a map only if the value is not null.
     * @param m The map.
     * @param key The key.
     * @param value The value.
     */
    public static void putIfNotNull(Map<String, Object> m, String key, Object value) {
        if (value != null) {
            m.put(key, value);
        }
    }

    /**
     * @description Gives the first value that is not blank.
     * @param values The values.
     * @return The value, or null.
     */
    public static String firstNonBlank(List<String> values) {
        for (String value : values) {
            if (String.isNotBlank(value)) {
                return value;
            }
        }
        return null;
    }

    private static Object parse(String body) {
        if (String.isBlank(body)) {
            throw new SpritesException('Sprites: the response body is empty.');
        }
        try {
            return JSON.deserializeUntyped(body);
        } catch (JSONException e) {
            throw new SpritesException('Sprites: the response body is not valid JSON.', e);
        }
    }
}
