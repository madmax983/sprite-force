@IsTest
private class SpritesValidatorTest {
    @IsTest
    static void acceptsValues() {
        SpritesValidator.requireValue(0, 'n');
        SpritesValidator.requireText('x', 't');
        Assert.isTrue(true, 'No exception for valid values');
    }

    @IsTest
    static void rejectsNullValue() {
        try {
            SpritesValidator.requireValue(null, 'widget');
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.areEqual('Sprites: widget is required.', e.getMessage());
        }
    }

    @IsTest
    static void rejectsBlankText() {
        for (String bad : new List<String>{ null, '', '  ' }) {
            try {
                SpritesValidator.requireText(bad, 'label');
                Assert.fail('Expected SpritesException');
            } catch (SpritesException e) {
                Assert.areEqual('Sprites: label is required.', e.getMessage());
            }
        }
    }
}
