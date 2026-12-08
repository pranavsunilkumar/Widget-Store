from pydantic import BaseModel, EmailStr, Field, field_validator
from typing import Optional, List, Dict, Any, Literal
from datetime import date, datetime

# User schemas
class UserBase(BaseModel):
    email: EmailStr
    name: str

class UserCreate(UserBase):
    password: str

class User(UserBase):
    id: int
    is_active: bool
    phone: Optional[str] = None
    dob: Optional[date] = None
    bio: Optional[str] = None
    avatar: Optional[str] = None
    created_at: datetime
    updated_at: Optional[datetime] = None
    
    class Config:
        from_attributes = True

class ProfileUpdate(BaseModel):
    """Editable profile fields. Email is deliberately not editable.

    The app sends every field on save, so an explicit null clears a field.
    """
    name: str = Field(min_length=1, max_length=100)
    phone: Optional[str] = Field(default=None, max_length=30)
    dob: Optional[date] = None
    bio: Optional[str] = Field(default=None, max_length=300)
    # base64 JPEG; the app resizes to ~512px, so this limit is generous.
    avatar: Optional[str] = Field(default=None, max_length=700_000)

    @field_validator("name")
    @classmethod
    def _name_not_blank(cls, v: str) -> str:
        v = v.strip()
        if not v:
            raise ValueError("Name cannot be blank")
        return v

    @field_validator("dob")
    @classmethod
    def _dob_not_future(cls, v: Optional[date]) -> Optional[date]:
        if v is not None and v > date.today():
            raise ValueError("Date of birth cannot be in the future")
        return v

# Widget Listing schemas
class WidgetListingBase(BaseModel):
    name: str
    description: str
    category: Optional[str] = None
    author: str
    version: str = "1.0.0"
    price: float = 0.0
    config_schema: Dict[str, Any]
    preview_image_url: Optional[str] = None
    is_featured: bool = False

class WidgetListingCreate(WidgetListingBase):
    pass

class WidgetListingUpdate(BaseModel):
    name: Optional[str] = None
    description: Optional[str] = None
    category: Optional[str] = None
    price: Optional[float] = None
    config_schema: Optional[Dict[str, Any]] = None
    preview_image_url: Optional[str] = None
    is_featured: Optional[bool] = None
    is_approved: Optional[bool] = None

class WidgetListing(WidgetListingBase):
    id: int
    download_count: int
    rating: float
    review_count: int
    is_approved: bool
    created_at: datetime
    updated_at: Optional[datetime] = None
    
    class Config:
        from_attributes = True

# Installed Widget schemas
class InstalledWidgetBase(BaseModel):
    id: str  # UUID
    name: str
    config: Dict[str, Any]
    is_enabled: bool = True
    placement: Optional[str] = None

class InstalledWidgetCreate(InstalledWidgetBase):
    user_id: int
    listing_id: int

class InstalledWidget(InstalledWidgetBase):
    user_id: int
    listing_id: int
    last_used: Optional[datetime] = None
    created_at: datetime
    updated_at: Optional[datetime] = None
    
    class Config:
        from_attributes = True

# Widget Usage schemas
class WidgetUsageBase(BaseModel):
    event_type: str
    duration_seconds: Optional[int] = None
    data: Optional[Dict[str, Any]] = None

class WidgetUsageCreate(WidgetUsageBase):
    widget_id: str

class WidgetUsage(WidgetUsageBase):
    id: int
    widget_id: str
    timestamp: datetime
    
    class Config:
        from_attributes = True

# Favorite schemas
class UserFavoriteBase(BaseModel):
    user_id: int
    listing_id: int

class UserFavoriteCreate(UserFavoriteBase):
    pass

class UserFavorite(UserFavoriteBase):
    id: int
    created_at: datetime
    
    class Config:
        from_attributes = True

# Authentication schemas
class Token(BaseModel):
    access_token: str
    token_type: str

class TokenData(BaseModel):
    username: Optional[str] = None

class LoginRequest(BaseModel):
    email: EmailStr
    password: str

class RegisterRequest(BaseModel):
    name: str
    email: EmailStr
    password: str


# Sync schemas (v2). Field names match the columns of the app's local SQLite
# tables. `updated_at` is optional so an older app build that does not send it
# still works (it then counts as last edited when it was created).
class SyncNotebookItem(BaseModel):
    id: str = Field(max_length=100)
    name: str = Field(max_length=200)
    color: int
    icon_key: str = Field(max_length=50)
    theme: str = Field(default="clean_light", max_length=50)
    texture: str = Field(default="plain", max_length=50)
    cover_type: str = Field(default="none", max_length=20)
    # Library id, colour, or a small base64 JPEG (the app resizes covers).
    cover_ref: Optional[str] = Field(default=None, max_length=600_000)
    created_at: int
    updated_at: Optional[int] = None

class SyncNoteItem(BaseModel):
    id: str = Field(max_length=100)
    notebook_id: str = Field(max_length=100)
    title: str = Field(max_length=1000)
    content: str
    raw_text: str
    summary: Optional[str] = None
    source_app: Optional[str] = None
    captured_via: str = Field(default="share", max_length=20)
    session_id: Optional[str] = Field(default=None, max_length=100)
    content_hash: Optional[str] = Field(default=None, max_length=100)
    summary_status: str = Field(default="done", max_length=20)
    included_in_notes: bool = True
    copied_at: Optional[int] = None
    created_at: int
    updated_at: Optional[int] = None

class SyncWidgetItem(BaseModel):
    id: str = Field(max_length=100)
    type: str
    name: str
    config: Dict[str, Any]
    placement: str
    enabled: bool
    source_listing_id: Optional[str] = None
    created_at: int
    updated_at: int

class SyncDocItem(BaseModel):
    notebook_id: str = Field(max_length=100)
    body: str
    tidied_through: int = 0
    updated_at: int

class SyncDeletedItem(BaseModel):
    kind: Literal["notebook", "note", "widget"]
    id: str = Field(max_length=100)
    deleted_at: int

class SyncPayload(BaseModel):
    widgets: List[SyncWidgetItem] = []
    notebooks: List[SyncNotebookItem] = []
    notes: List[SyncNoteItem] = []
    docs: List[SyncDocItem] = []
    deleted: List[SyncDeletedItem] = []

class SyncPullResponse(SyncPayload):
    # Pass this back as `since` on the next pull to receive only newer changes.
    cursor: int = 0

SyncPushRequest = SyncPayload
