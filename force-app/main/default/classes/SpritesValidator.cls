/**
 * @description Argument checks. Each check throws SpritesException before the callout.
 */
public with sharing class SpritesValidator {
    /**
     * @description Makes sure that a value is not null.
     * @param value The value.
     * @param name The argument name for the message.
     */
    public static void requireValue(Object value, String name) {
        if (value == null) {
            throw new SpritesException('Sprites: ' + name + ' is required.');
        }
    }

    /**
     * @description Makes sure that a text is not blank.
     * @param value The text.
     * @param name The argument name for the message.
     */
    public static void requireText(String value, String name) {
        if (String.isBlank(value)) {
            throw new SpritesException('Sprites: ' + name + ' is required.');
        }
    }
}
