function Format-IdleExchangeOnlineAutoReplyMessage {
    <#
    .SYNOPSIS
    Converts the text of an automatic reply into a form for the comparison.

    .DESCRIPTION
    Exchange Online changes a text when it stores it. It adds and removes tags and comments, moves line breaks, and writes
    characters, attributes and styles in another way, for example `&` as `&amp;` and `<br/>` as `<br>`. The text before and
    after that has the same form here.

    Spaces and line breaks next to a tag do not count, because Exchange Online adds line breaks there.

    .PARAMETER Message
    Text of the automatic reply, as plain text or HTML.

    .OUTPUTS
    System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()]
        [AllowEmptyString()]
        [AllowNull()]
        [string] $Message
    )

    # Exchange Online adds or removes these parts. A style stays, although Exchange Online writes it into a comment.
    $text = $Message -replace '<!DOCTYPE[^>]*>|</?(html|head|body|tbody)\b[^>]*>|<meta\b[^>]*>|(?s:<title\b.*?</title>)', ''
    $text = $text -replace '(?s)(<style\b.*?</style>)|<!--.*?-->', '$1'

    # In tags and styles, only the quotes, spaces, semicolons and the case can differ. The mark keeps a tag different from
    # the text &lt;p&gt;, which is <p> after the decoding. Not \s around a tag, because it also matches a non-breaking space.
    $text = $text -replace '(?s)[ \t\r\n]*(<style\b.*?</style>|</?[a-z][^>]*>)[ \t\r\n]*', {
        $tag = [System.Net.WebUtility]::HtmlDecode($_.Groups[1].Value)
        '<tag:' + ($tag -replace '<!--|-->|[\s"'';]' -replace '/>$', '>').ToLowerInvariant()
    }
    $text = $text -replace '[ \t\r\n]+', ' '

    return [System.Net.WebUtility]::HtmlDecode($text).Trim()
}
