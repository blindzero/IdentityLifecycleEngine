function Format-IdleExchangeOnlineAutoReplyMessage {
    <#
    .SYNOPSIS
    Converts the text of an automatic reply into a form for the comparison.

    .DESCRIPTION
    Exchange Online changes a text when it stores it. It adds html and body tags, moves line breaks, and writes characters in
    another way, for example `&` as `&amp;` and `&uuml;` as `ü`. The text before and after that has the same form here.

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

    $text = $Message -replace '<!DOCTYPE[^>]*>|</?(html|head|body)\b[^>]*>', ''

    # The mark keeps a tag different from the text &lt;p&gt;, which is <p> after the decoding.
    # Not \s, because it also matches a non-breaking space.
    $text = $text -replace '[ \t\r\n]*<([a-z/!][^>]*?)[ \t\r\n]*/?>[ \t\r\n]*', '<tag:$1>' -replace '[ \t\r\n]+', ' '

    return [System.Net.WebUtility]::HtmlDecode($text).Trim()
}
