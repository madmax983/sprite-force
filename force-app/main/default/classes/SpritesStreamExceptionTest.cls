@IsTest
private class SpritesStreamExceptionTest {
    @IsTest
    static void keepsEventsAndCode() {
        List<Map<String, Object>> events = new List<Map<String, Object>>{
            new Map<String, Object>{ 'type' => 'info' },
            new Map<String, Object>{ 'type' => 'error', 'error' => 'boom', 'code' => 'E1' }
        };
        SpritesStreamException e = SpritesStreamException.fromEvents(events, events[1]);
        Assert.areEqual('E1', e.errorCode);
        Assert.areEqual(2, e.events.size());
        Assert.isTrue(e.getMessage().contains('boom'), e.getMessage());
        Assert.isInstanceOfType(e, SpritesException.class);
    }

    @IsTest
    static void missingTextUsesDefault() {
        Map<String, Object> errorEvent = new Map<String, Object>{ 'type' => 'error' };
        SpritesStreamException e = SpritesStreamException.fromEvents(
            new List<Map<String, Object>>{ errorEvent },
            errorEvent
        );
        Assert.isTrue(e.getMessage().contains('error event'), e.getMessage());
    }
}
