---
external help file: IdLE-help.xml
Module Name: IdLE
online version:
schema: 2.0.0
---

# Test-IdleWorkflow

## SYNOPSIS
Validates an IdLE workflow definition file.

## SYNTAX

```
Test-IdleWorkflow [-WorkflowPath] &lt;String&gt; [[-Request] &lt;Object&gt;] [-ProgressAction &lt;ActionPreference&gt;]
 [&lt;CommonParameters&gt;]
```

## DESCRIPTION
Loads and strictly validates a workflow definition (PSD1): its structure and the With keys of all steps in Steps and
OnFailureSteps.
Unknown and missing With keys are errors, including nested keys.
All findings are reported in one
exception.

The check is static.
It does not check With values and does not resolve templates; New-IdlePlan does this for a
concrete request.
Step types without loaded metadata (for example from a step pack that is not imported) write a
warning, and their With keys are not checked.

## EXAMPLES

### EXAMPLE 1
```
Test-IdleWorkflow -WorkflowPath ./workflows/joiner.psd1 -Request $request
```

### EXAMPLE 2
```
Import-Module IdLE, Contoso.IdLE.Steps
Test-IdleWorkflow -WorkflowPath ./workflows/joiner.psd1
```

Imports a custom step pack first, so that the With keys of its steps are checked too.

## PARAMETERS

### -WorkflowPath
Path to the workflow definition file (PSD1).

```yaml
Type: String
Parameter Sets: (All)
Aliases:

Required: True
Position: 1
Default value: None
Accept pipeline input: False
Accept wildcard characters: False
```

### -Request
Optional lifecycle request for validating compatibility (LifecycleEvent match).

```yaml
Type: Object
Parameter Sets: (All)
Aliases:

Required: False
Position: 2
Default value: None
Accept pipeline input: False
Accept wildcard characters: False
```

### -ProgressAction
Common parameter (PowerShell 7.4 and later). Controls how PowerShell responds to progress updates of this command.

```yaml
Type: ActionPreference
Parameter Sets: (All)
Aliases: proga

Required: False
Position: Named
Default value: None
Accept pipeline input: False
Accept wildcard characters: False
```

### CommonParameters
This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable, -InformationAction, -InformationVariable, -OutVariable, -OutBuffer, -PipelineVariable, -Verbose, -WarningAction, and -WarningVariable. For more information, see [about_CommonParameters](http://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

## OUTPUTS

### System.Object
## NOTES

## RELATED LINKS
