@IsTest
private class SpritesJsonTest {
    @IsTest
    static void parseObjectReadsMap() {
        Map<String, Object> m = SpritesJson.parseObject('{"a":"b","n":1}');
        Assert.areEqual('b', SpritesJson.getString(m, 'a'));
        Assert.areEqual(1, SpritesJson.getInteger(m, 'n'));
    }

    @IsTest
    static void parseObjectRejectsArrayAndBadJson() {
        for (String bad : new List<String>{ '[1]', 'not json', '' }) {
            try {
                SpritesJson.parseObject(bad);
                Assert.fail('Expected SpritesException for: ' + bad);
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().startsWith('Sprites:'), e.getMessage());
            }
        }
    }

    @IsTest
    static void parseArrayHandlesNull() {
        Assert.areEqual(0, SpritesJson.parseArray('null').size());
        Assert.areEqual(0, SpritesJson.parseArray('').size());
        Assert.areEqual(2, SpritesJson.parseArray('[{"a":1},{"a":2}]').size());
    }

    @IsTest
    static void parseArrayRejectsObject() {
        try {
            SpritesJson.parseArray('{"a":1}');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('array'), e.getMessage());
        }
    }

    @IsTest
    static void parseNdjsonSkipsBlankAndKeepalive() {
        String body =
            '{"type":"info","data":"a"}\r\n' +
            '\n' +
            '{"type":"keepalive"}\n' +
            '   \n' +
            '{"type":"complete","data":"b"}';
        List<Map<String, Object>> events = SpritesJson.parseNdjson(body);
        Assert.areEqual(2, events.size());
        Assert.areEqual('info', events[0].get('type'));
        Assert.areEqual('complete', events[1].get('type'));
    }

    @IsTest
    static void parseNdjsonHandlesCrLfAndNoFinalNewline() {
        List<Map<String, Object>> events = SpritesJson.parseNdjson('{"n":1}\r\n\r\n{"n":2}\r\n{"n":3}');
        Assert.areEqual(3, events.size());
        Assert.areEqual(3, events[2].get('n'));
    }

    @IsTest
    static void parseNdjsonReadsManyLines() {
        List<String> lines = new List<String>();
        for (Integer i = 0; i < 2000; i++) {
            lines.add('{"type":"stdout","data":"line ' + i + '"}');
        }
        List<Map<String, Object>> events = SpritesJson.parseNdjson(String.join(lines, '\n') + '\n');
        Assert.areEqual(2000, events.size());
        Assert.areEqual('line 1999', events[1999].get('data'));
    }

    @IsTest
    static void parseNdjsonRejectsLineThatIsNotObject() {
        try {
            SpritesJson.parseNdjson('{"n":1}\n[1]');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('line 2'), e.getMessage());
        }
    }

    @IsTest
    static void numberGettersRejectOverflow() {
        Map<String, Object> m = new Map<String, Object>{
            'big' => 3000000000L,
            'huge' => Decimal.valueOf('100000000000000000000')
        };
        Assert.areEqual(3000000000L, SpritesJson.getLong(m, 'big'));
        try {
            SpritesJson.getInteger(m, 'big');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('big'), e.getMessage());
        }
        try {
            SpritesJson.getLong(m, 'huge');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('huge'), e.getMessage());
        }
    }

    @IsTest
    static void numberGetterRejectsBoolean() {
        try {
            SpritesJson.getDecimal(new Map<String, Object>{ 'x' => true }, 'x');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('x'), e.getMessage());
        }
    }

    @IsTest
    static void parseNdjsonEmptyBody() {
        Assert.areEqual(0, SpritesJson.parseNdjson(null).size());
        Assert.areEqual(0, SpritesJson.parseNdjson('').size());
    }

    @IsTest
    static void parseNdjsonRejectsBadLine() {
        try {
            SpritesJson.parseNdjson('{"type":"info"}\nnot-json');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('line 2'), e.getMessage());
        }
    }

    @IsTest
    static void numberGettersCoerceTypes() {
        Map<String, Object> m = SpritesJson.parseObject('{"i":5,"big":9007199254740993,"d":1.5,"s":"7","nil":null}');
        Assert.areEqual(5, SpritesJson.getInteger(m, 'i'));
        Assert.areEqual(5L, SpritesJson.getLong(m, 'i'));
        Assert.areEqual(9007199254740993L, SpritesJson.getLong(m, 'big'));
        Assert.areEqual(1.5, SpritesJson.getDecimal(m, 'd'));
        Assert.areEqual(Decimal.valueOf(5), SpritesJson.getDecimal(m, 'i'));
        Assert.areEqual(1, SpritesJson.getInteger(m, 'd'));
        Assert.areEqual(7, SpritesJson.getInteger(m, 's'));
        Assert.isNull(SpritesJson.getInteger(m, 'nil'));
        Assert.isNull(SpritesJson.getLong(m, 'missing'));
        Assert.isNull(SpritesJson.getDecimal(null, 'i'));
    }

    @IsTest
    static void numberGetterRejectsText() {
        Map<String, Object> m = new Map<String, Object>{ 'x' => 'abc' };
        try {
            SpritesJson.getInteger(m, 'x');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('x'), e.getMessage());
        }
    }

    @IsTest
    static void stringAndBooleanGetters() {
        Map<String, Object> m = SpritesJson.parseObject('{"b":true,"f":false,"n":3,"s":"x","bs":"true"}');
        Assert.isTrue(SpritesJson.getBoolean(m, 'b'));
        Assert.isFalse(SpritesJson.getBoolean(m, 'f'));
        Assert.isTrue(SpritesJson.getBoolean(m, 'bs'));
        Assert.isNull(SpritesJson.getBoolean(m, 'missing'));
        Assert.areEqual('3', SpritesJson.getString(m, 'n'));
        Assert.areEqual('x', SpritesJson.getString(m, 's'));
        Assert.isNull(SpritesJson.getString(m, 'missing'));
    }

    @IsTest
    static void collectionGetters() {
        Map<String, Object> m = SpritesJson.parseObject(
            '{"l":["a","b"],"ml":[{"k":1},{"k":2}],"o":{"x":"y"},"nil":null,"notList":"z"}'
        );
        Assert.areEqual(new List<String>{ 'a', 'b' }, SpritesJson.getStringList(m, 'l'));
        Assert.areEqual(2, SpritesJson.getMapList(m, 'ml').size());
        Assert.areEqual('y', SpritesJson.getMap(m, 'o').get('x'));
        Assert.isNull(SpritesJson.getStringList(m, 'nil'));
        Assert.isNull(SpritesJson.getMapList(m, 'missing'));
        Assert.areEqual(0, SpritesJson.getMapListOrEmpty(m, 'missing').size());
        Assert.areEqual(2, SpritesJson.getMapListOrEmpty(m, 'ml').size());
        Assert.areEqual(0, SpritesJson.toMapList(null).size());
        Assert.areEqual(1, SpritesJson.toMapList(new List<Object>{ 'x', new Map<String, Object>() }).size());
        Assert.isNull(SpritesJson.getMap(m, 'nil'));
        Assert.isNull(SpritesJson.getMap(m, 'notList'));
        Assert.isNull(SpritesJson.getStringList(m, 'notList'));
        Assert.areEqual('y', SpritesJson.getStringMap(m, 'o').get('x'));
        Assert.isNull(SpritesJson.getStringMap(m, 'nil'));
    }

    @IsTest
    static void parseDatetimeVariants() {
        Datetime expected = Datetime.newInstanceGmt(2026, 1, 9, 10, 20, 30);
        Assert.areEqual(expected, SpritesJson.parseDatetime('2026-01-09T10:20:30Z'));
        Assert.areEqual(expected, SpritesJson.parseDatetime('2026-01-09T10:20:30.000Z'));
        Assert.areEqual(
            expected.addSeconds(0).getTime() + 123,
            SpritesJson.parseDatetime('2026-01-09T10:20:30.123456789Z').getTime()
        );
        Assert.areEqual(expected.getTime() + 500, SpritesJson.parseDatetime('2026-01-09T10:20:30.5Z').getTime());
        Assert.areEqual(expected, SpritesJson.parseDatetime('2026-01-09T12:20:30+02:00'));
        Assert.areEqual(expected, SpritesJson.parseDatetime('2026-01-09T05:20:30.000-05:00'));
        Assert.areEqual(expected, SpritesJson.parseDatetime('2026-01-09 10:20:30Z'));
        Assert.areEqual(expected, SpritesJson.parseDatetime('2026-01-09t10:20:30z'));
    }

    @IsTest
    static void parseDatetimeBadInputReturnsNull() {
        for (String bad : new List<String>{ null, '', 'yesterday', '2026-13-45T99:99:99Z', '2026-01-09' }) {
            Assert.isNull(SpritesJson.parseDatetime(bad), 'Input: ' + bad);
        }
    }

    @IsTest
    static void getDatetimeReadsMap() {
        Map<String, Object> m = new Map<String, Object>{ 't' => '2026-01-09T10:20:30Z', 'n' => null };
        Assert.areEqual(Datetime.newInstanceGmt(2026, 1, 9, 10, 20, 30), SpritesJson.getDatetime(m, 't'));
        Assert.isNull(SpritesJson.getDatetime(m, 'n'));
    }

    @IsTest
    static void formatDatetimeIsIsoUtc() {
        Assert.areEqual(
            '2026-01-09T10:20:30Z',
            SpritesJson.formatDatetime(Datetime.newInstanceGmt(2026, 1, 9, 10, 20, 30))
        );
        Assert.isNull(SpritesJson.formatDatetime(null));
    }

    @IsTest
    static void putIfNotNullSkipsNull() {
        Map<String, Object> m = new Map<String, Object>();
        SpritesJson.putIfNotNull(m, 'a', null);
        SpritesJson.putIfNotNull(m, 'b', 'x');
        Assert.isFalse(m.containsKey('a'));
        Assert.areEqual('x', m.get('b'));
    }
}
