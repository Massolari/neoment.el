# Spec Delta

## ADDED Requirements

### Requirement: Inline image size ignores unusable dimensions
When an inline image's maximum size is computed, a known width or height SHALL cap that limit only when it is a number of at least 1. Any other value SHALL be treated as unknown, so the window limit applies to that dimension. Computing the size SHALL never signal an error.

#### Scenario: Non-number dimensions
- **WHEN** an inline image's maximum size is computed for a window with a 960-pixel width limit and a 200-pixel height limit, and the image width is `"300"` and the height is `"100"`
- **THEN** the maximum size is 960 by 200 and no error is signaled

#### Scenario: Non-positive dimensions
- **WHEN** an inline image's maximum size is computed for the same window, with image width `0` and height `-5`
- **THEN** the maximum size is 960 by 200

#### Scenario: Fractional dimensions below 1
- **WHEN** an inline image's maximum size is computed for the same window, with image width `0.5` and height `0.5`
- **THEN** the maximum size is 960 by 200

#### Scenario: Valid dimensions still cap the size
- **WHEN** an inline image's maximum size is computed for the same window, with image width `300` and height `100`
- **THEN** the maximum size is 300 by 100
