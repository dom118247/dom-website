locals {
  origins = ["https://${var.domain_name}", "https://www.${var.domain_name}"]
}

data "aws_caller_identity" "contact" {}

resource "aws_iam_role" "contact" {
  name = "dom-website-contact"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "contact" {
  role = aws_iam_role.contact.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "ssm:GetParameter"
        Resource = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.contact.account_id}:parameter/dom-website/contact-email"
      },
      {
        Effect   = "Allow"
        Action   = "ses:SendEmail"
        Resource = "arn:aws:ses:${var.aws_region}:${data.aws_caller_identity.contact.account_id}:identity/*"
      }
    ]
  })
}

resource "aws_lambda_function" "contact" {
  function_name    = "dom-website-contact"
  role             = aws_iam_role.contact.arn
  runtime          = "python3.12"
  handler          = "contact.handler"
  timeout          = 10
  filename         = "contact.zip"
  source_code_hash = filebase64sha256("contact.zip")
  environment {
    variables = {
      ORIGINS = join(",", local.origins)
    }
  }
}

resource "aws_apigatewayv2_api" "contact" {
  name          = "dom-website-contact"
  protocol_type = "HTTP"
  cors_configuration {
    allow_origins = local.origins
    allow_methods = ["POST"]
    allow_headers = ["content-type"]
  }
}

resource "aws_apigatewayv2_integration" "contact" {
  api_id                 = aws_apigatewayv2_api.contact.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.contact.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "contact" {
  api_id    = aws_apigatewayv2_api.contact.id
  route_key = "POST /contact"
  target    = "integrations/${aws_apigatewayv2_integration.contact.id}"
}

resource "aws_apigatewayv2_stage" "contact" {
  api_id      = aws_apigatewayv2_api.contact.id
  name        = "$default"
  auto_deploy = true
  default_route_settings {
    throttling_burst_limit = 3
    throttling_rate_limit  = 0.1
  }
}

resource "aws_lambda_permission" "contact" {
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.contact.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.contact.execution_arn}/*/POST/contact"
}

output "contact_endpoint" {
  value = "${aws_apigatewayv2_api.contact.api_endpoint}/contact"
}
