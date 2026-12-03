# Repository for the p2-hello app image
resource "aws_ecr_repository" "p2_hello" {
  name                 = "p2-hello"
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }
}

import {
  to = aws_ecr_repository.p2_hello
  id = "p2-hello"
}
