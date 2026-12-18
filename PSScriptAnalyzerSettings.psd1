@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        'PSAvoidUsingWriteHost',                        # console UI is intentional
        'PSUseShouldProcessForStateChangingFunctions',  # every change is backed up and reversible instead
        'PSUseSingularNouns',
        'PSReviewUnusedParameter',                      # WPF event handlers receive (sender, args)
        'PSUseBOMForUnicodeEncodedFile'                 # files are kept pure ASCII (tested)
    )
}
